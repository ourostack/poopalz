// Passes everything between the phones and the API. When asked, it holds the answer to the next GET /v1/log, as on a slow
// connection. The API has answered by then, so what's held is the backup as it was. A space every 2 s keeps the app waiting.
import http from "node:http";
import net from "node:net";
let armed = false, held = null, deletes = 0;
export const slow = {
  on() { armed = true; held = null; deletes = 0; },
  off() { armed = false; const had = held; held = null; had?.(); return Boolean(had); },
  get holding() { return Boolean(held); },
  get deletes() { return deletes; },
};
export function slowWire(from, to) {
  const ends = new Set();
  const server = http.createServer((ask, answer) => {
    const isLog = ask.url.startsWith("/v1/log"), hold = isLog && ask.method === "GET" && armed;
    if (hold) armed = false;
    const headers = { ...ask.headers };
    if (hold) delete headers["accept-encoding"];
    const up = http.request({ host: "127.0.0.1", port: to, method: ask.method, path: ask.url, headers }, (got) => {
      if (isLog) console.log(`wire: ${ask.method} ${ask.url} ${got.statusCode}${hold ? " HELD" : ""}`);
      if (isLog && ask.method === "DELETE" && got.statusCode === 200) deletes += 1;
      const head = { ...got.headers };
      if (!hold) { answer.writeHead(got.statusCode, head); return got.pipe(answer); }
      delete head["content-length"]; delete head["transfer-encoding"];
      const parts = [];
      got.on("data", (part) => parts.push(part)).on("end", () => {
        answer.writeHead(got.statusCode, head); answer.write(" ");
        const drip = setInterval(() => answer.write(" "), 2000);
        answer.on("close", () => clearInterval(drip));
        held = () => { clearInterval(drip); console.log("wire: let the held answer go"); answer.end(Buffer.concat(parts)); };
      });
    });
    up.on("error", () => answer.destroy());
    ask.pipe(up);
  });
  server.on("upgrade", (ask, phone, first) => {
    const api = net.connect(to, "127.0.0.1", () => {
      const lines = [`${ask.method} ${ask.url} HTTP/1.1`];
      for (let i = 0; i < ask.rawHeaders.length; i += 2) lines.push(`${ask.rawHeaders[i]}: ${ask.rawHeaders[i + 1]}`);
      api.write(lines.join("\r\n") + "\r\n\r\n"); if (first.length) api.write(first);
      phone.pipe(api); api.pipe(phone);
    });
    for (const [end, other] of [[phone, api], [api, phone]]) { end.on("error", () => {}); end.on("close", () => other.destroy()); }
  });
  server.on("connection", (end) => { ends.add(end); end.on("close", () => ends.delete(end)); });
  return {
    mend: () => new Promise((resolve, reject) => { server.once("error", reject).listen(from, "127.0.0.1", resolve); }),
    cut: () => new Promise((resolve) => { server.close(resolve); for (const end of ends) end.destroy(); }),
  };
}
