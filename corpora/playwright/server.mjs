import { createServer } from "node:http";
import { readFileSync } from "node:fs";

const page = readFileSync(new URL("./app/index.html", import.meta.url));
const port = Number(process.env.PORT ?? 4173);

createServer((req, res) => {
  if (req.url === "/health") {
    res.writeHead(200, { "content-type": "text/plain" });
    res.end("ok");
    return;
  }
  res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
  res.end(page);
}).listen(port, "127.0.0.1");
