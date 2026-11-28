// Sets fields of a ViewmodelProfile .tres (data/viewmodel/<id>.tres) from the command line, keeping the rest:
//   node tools/set_viewmodel_profile.js <id> key=value [key=value ...]
// Values are written as Godot text: grip_position="Vector3(0, -0.03, 0.06)" handle_roll=180 show_hand=true
// finger_pose='&"Open"'. A key that is not in the file yet is added at the end of the [resource] section.
const fs = require("fs");
const [id, ...pairs] = process.argv.slice(2);
if (!id || pairs.length === 0) {
	console.error("usage: node tools/set_viewmodel_profile.js <item_id> key=value ...");
	process.exit(1);
}
const path = `data/viewmodel/${id}.tres`;
let lines = fs.readFileSync(path, "utf8").replace(/\r\n/g, "\n").split("\n");
for (const pair of pairs) {
	const eq = pair.indexOf("=");
	const key = pair.slice(0, eq);
	const value = pair.slice(eq + 1);
	const i = lines.findIndex((l) => l.startsWith(key + " = "));
	if (i >= 0) {
		lines[i] = `${key} = ${value}`;
	} else {
		while (lines.length && lines[lines.length - 1] === "") lines.pop();
		lines.push(`${key} = ${value}`);
	}
}
fs.writeFileSync(path, lines.join("\n").replace(/\n*$/, "\n"));
console.log(`${path}: ${pairs.length} field(s) set`);
