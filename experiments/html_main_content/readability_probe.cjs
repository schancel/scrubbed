// Offline adapter; install @mozilla/readability and jsdom in a private directory.
// jsdom default configuration does not execute page scripts or load resources.
const { Readability } = require("@mozilla/readability");
const { JSDOM, VirtualConsole } = require("jsdom");
const fs = require("node:fs");
for (const path of process.argv.slice(2)) {
  let dom;
  try {
    dom = new JSDOM(fs.readFileSync(path,"utf8"), {virtualConsole:new VirtualConsole()});
    const article = new Readability(dom.window.document).parse();
    const text = article?.textContent || "";
    console.log(JSON.stringify({status:text?"selected":"abstained",text}));
  } catch {
    console.log(JSON.stringify({status:"failed",text:""}));
  } finally {
    dom?.window.close();
  }
}
