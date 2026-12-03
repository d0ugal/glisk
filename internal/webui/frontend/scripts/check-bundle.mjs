// Fails the build if d3-transition's selection patch was tree-shaken away.
// d3 declares sideEffects:false, so without an explicit side-effect import
// Vite drops selection.prototype.transition/interrupt and every zoom throws.
import { readdirSync, readFileSync } from "node:fs";

const dir = new URL("../dist/assets/", import.meta.url);
const js = readdirSync(dir)
    .filter((f) => f.endsWith(".js"))
    .map((f) => readFileSync(new URL(f, dir), "utf8"))
    .join("\n");

for (const method of ["interrupt", "transition"]) {
    if (!js.includes(`prototype.${method}=`)) {
        console.error(`bundle is missing selection.prototype.${method} (d3-transition was tree-shaken)`);
        process.exit(1);
    }
}
console.log("bundle check: d3-transition present");
