import assert from "node:assert/strict";
import test from "node:test";
import { EventEmitter } from "node:events";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import http from "node:http";
import path from "node:path";
import { appOn, camera, codeReader, wire } from "./walk-api.mjs";

test("finds each address's newest code, however the output is cut up", () => {
  const reader = codeReader();
  const email = (to, code) => `send_email binding called with MessageBuilder:\nFrom: "Poopalz" <support@poopalz.com>\nTo: ${to}\nSubject: ${code} is your Poopalz code\n\n`;
  const text = email("kim@example.com", "111111") + email("sam@example.com", "222222") + email("kim@example.com", "333333");
  for (const letter of text) reader.read(letter);
  assert.deepEqual([...reader.codes], [["kim@example.com", "333333"], ["sam@example.com", "222222"]]);
});

test("knows when a phone has registered for pushes", () => {
  const reader = codeReader();
  reader.read("[wrangler:info] POST /v1/devices 400 Bad Request (3ms)\n");
  assert.equal(reader.device, false);
  reader.read("[wrangler:info] POST /v1/devices 201 Created (6ms)\n");
  assert.equal(reader.device, true);
});

test("films the walk's phones, and only those, and finishes each film", async () => {
  const folder = mkdtempSync(path.join(tmpdir(), "films-"));
  const started = [];
  const signals = [];
  const start = (_, args) => {
    started.push(args);
    const film = Object.assign(new EventEmitter(), { stderr: new EventEmitter(), kill: (signal) => { signals.push(signal); film.emit("exit", 0); } });
    setImmediate(() => film.stderr.emit("data", "Recording started"));
    return film;
  };
  const list = () => JSON.stringify({ devices: { ios: [{ name: "two-phones-A-12", udid: "A" }, { name: "iPhone 18", udid: "B" }] } });
  const films = camera(folder, { list, start });
  await films.start();
  await films.start();
  assert.deepEqual(started.map((args) => [args[2], args.at(-1)]), [["A", path.join(folder, "two-phones-A.mp4")]]);
  await films.stop();
  assert.deepEqual(signals, ["SIGINT"]);
  await camera(undefined, { list, start }).start();
  assert.equal(started.length, 1);
});

test("the signal can go and come back", async () => {
  const api = http.createServer((_, response) => response.end("here")).listen(0, "127.0.0.1");
  await new Promise((resolve) => api.once("listening", resolve));
  const spare = http.createServer().listen(0, "127.0.0.1");
  await new Promise((resolve) => spare.once("listening", resolve));
  const { port } = spare.address();
  await new Promise((resolve) => spare.close(resolve));
  const ask = () => fetch(`http://127.0.0.1:${port}/`).then((response) => response.text());
  const signal = wire(port, api.address().port);
  await signal.mend();
  assert.equal(await ask(), "here");
  await signal.cut();
  await assert.rejects(ask);
  await signal.mend();
  assert.equal(await ask(), "here");
  await signal.cut();
  api.close();
  api.closeAllConnections();
});

test("puts only Poopalz to sleep, and only on the simulator that asked", () => {
  const at = (pid, simulator, rest) => `${String(pid).padStart(5)} /Users/runner/Library/Developer/CoreSimulator/Devices/${simulator}/data/Containers/Bundle/Application/X/${rest}`;
  const [nora, felix] = ["7BA30EB6-6D89-4018-8460-C8CD49528ADE", "0855071C-3749-4E74-9561-6BB2DCEA78B7"];
  const list = [at(41, nora, "Poopalz.app/Poopalz -PoopalzReset YES"), at(42, felix, "Poopalz.app/Poopalz"), at(43, nora, "PoopalzTwoPhones-Runner.app/PoopalzTwoPhones-Runner"), at(44, nora, "Poopalz.app/PlugIns/Widgets.appex/Widgets")].join("\n");
  assert.deepEqual(appOn(nora, list), [41]);
});
