/* Inlines CSS, JS and data into a single self-contained page at dist/index.html.
   The result opens straight from the file system and is what gets published. */
import { readFile, writeFile, mkdir } from "node:fs/promises";
import { join } from "node:path";

const root = new URL("..", import.meta.url).pathname;
const read = p => readFile(join(root, p), "utf8");

const dataFiles = ["national", "regions", "municipalities", "regulation", "listings", "sources"];
const scripts = ["util", "charts", "calc", "views-market", "views-reg", "app"];

const data = {};
for (const f of dataFiles) data[f] = JSON.parse(await read(`data/${f}.json`));

const css = await read("assets/css/app.css");
const js = (await Promise.all(scripts.map(s => read(`assets/js/${s}.js`)))).join("\n");
const shellOnly = process.argv.includes("--fragment");

const head = `<title>Mercado</title>
<meta name="description" content="Spanish real estate market intelligence: national panorama, regional drill-down, the regulatory layer and listing-level analysis.">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Archivo:wght@400;600;700&family=IBM+Plex+Mono:wght@400;500&family=Source+Sans+3:wght@400;600;700&display=swap">
<style>
${css}
</style>`;

const body = `<div id="app"></div>
<script>window.__DATA__ = ${JSON.stringify(data).replace(/<\//g, "<\\/")};</script>
<script>
${js}
</script>`;

await mkdir(join(root, "dist"), { recursive: true });

if (shellOnly) {
  /* Fragment form: head content + body, no document skeleton. */
  await writeFile(join(root, "dist/artifact.html"), `${head}\n${body}\n`);
  console.log("wrote dist/artifact.html");
} else {
  await writeFile(join(root, "dist/index.html"),
    `<!doctype html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1">\n${head}\n</head>\n<body>\n${body}\n</body>\n</html>\n`);
  console.log("wrote dist/index.html");
}
