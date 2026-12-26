import test from "node:test";
import assert from "node:assert/strict";
import { mainPids, ownsListener, parseEndpoint } from "../macos.mjs";
import { isEligibleCodexTarget } from "../prism/target-filter.mjs";

const path = "/devtools/browser/9ac59f39-37d3-492f-af61-31ceae7c7171";
const port = "58302";

test("accept Electron's DevToolsActivePort with or without a trailing newline", () => {
  for (const text of [port + "\n" + path, port + "\r\n" + path + "\r\n"]) {
    assert.deepEqual(parseEndpoint(text), { port, path });
  }
});

test("reject invalid ports, other targets and extra endpoint data", () => {
  for (const value of ["0", "-1", "65536", "1.1", "80/tcp", "localhost:22"]) {
    assert.equal(parseEndpoint(value + "\n" + path), null);
  }
  for (const value of ["/devtools/page/123", path + "?q=x", path + "/../", path + "\nextra"]) {
    assert.equal(parseEndpoint(port + "\n" + value), null);
  }
});

test("match only the selected main executable, including paths with spaces", () => {
  const exe = "/Users/Test User/Applications/ChatGPT.app/Contents/MacOS/ChatGPT";
  const processes = [
    "  17 " + exe,
    "  18 " + exe + " Helper",
    "  19 /tmp/ChatGPT.app/Contents/MacOS/ChatGPT",
    "  21 " + exe,
  ].join("\n");
  assert.deepEqual(mainPids(processes, exe), ["17", "21"]);
});

test("require the exact IPv4 loopback listener under a matching pid", () => {
  const pids = ["17", "21"];
  const match = (records) => ownsListener(records, pids, port);
  assert.ok(match("p21\nf78\nn127.0.0.1:58302\n"));
  assert.ok(!match("p17\nf3\nn127.0.0.1:5830\np18\nf79\nn127.0.0.1:58302\n"));
  assert.ok(!match("p17\nf12\nn*:58302\n"));
  assert.ok(!match("p21\nf12\nn192.168.0.1:58302\n"));
});

test("include chat windows and exclude overlays, browser pages and login sites", () => {
  const eligible = (url) => isEligibleCodexTarget({
    type: "page", url, webSocketDebuggerUrl: "ws://127.0.0.1:58302/devtools/page/abc",
  });
  assert.ok(eligible("app://-/index.html"));
  assert.ok(eligible("app://-/detached-window.html"));
  assert.ok(!eligible("app://-/index.html?initialRoute=%2Favatar-overlay"));
  assert.ok(!eligible("https://auth.openai.com/index.html"));
  assert.ok(!eligible("app://-/browser.html"));
});
