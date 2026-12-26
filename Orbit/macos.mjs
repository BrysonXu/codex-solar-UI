// macOS Electron builds of ChatGPT and Codex share a bundle ID and a profile.
import { execFileSync } from "node:child_process";
import { existsSync, lstatSync, readFileSync, realpathSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const requirement = 'anchor apple generic and identifier "com.openai.codex" and certificate leaf[subject.OU] = "2DC432GLL2"';
const apps = ["/Applications", join(homedir(), "Applications")].flatMap((dir) =>
  ["ChatGPT.app", "Codex.app"].map((name) => join(dir, name)),
);

function run(file, args) {
  return execFileSync(file, args, { encoding: "utf8", timeout: 15000, stdio: ["ignore", "pipe", "pipe"] });
}

export function parseEndpoint(contents) {
  const match = /^([1-9]\d{0,4})\r?\n(\/devtools\/browser\/[a-f0-9-]+)\r?\n?$/i.exec(contents);
  if (!match || Number(match[1]) > 65535) return null;
  return { port: match[1], path: match[2] };
}

function readEndpoint(file) {
  try {
    const stat = lstatSync(file);
    if (!stat.isFile() || stat.uid !== process.getuid() || stat.size > 4096) return null;
    return parseEndpoint(readFileSync(file, "utf8"));
  } catch (err) {
    if (err.code === "ENOENT") return null;
    throw err;
  }
}

export function mainPids(list, executable) {
  const pids = [];
  for (const line of list.split("\n")) {
    const match = /^\s*(\d+)\s+(.+)$/.exec(line);
    if (match && match[2] === executable) pids.push(match[1]);
  }
  return pids;
}

// lsof -F also emits file descriptor records (f...) on macOS.
export function ownsListener(output, pids, port) {
  let owner;
  for (const line of output.split("\n")) {
    if (line.startsWith("p")) owner = line.slice(1);
    if (line === "n127.0.0.1:" + port && pids.includes(owner)) return true;
  }
  return false;
}

function verifyListener(pids, port) {
  try {
    const output = run("/usr/sbin/lsof", [
      "-nP", "-a", "-p", pids.join(","), "-iTCP:" + port, "-sTCP:LISTEN", "-Fpn",
    ]);
    return ownsListener(output, pids, port);
  } catch (err) {
    if (err.status === 1) return false; // Stale DevToolsActivePort, or still starting.
    throw err;
  }
}

export function createMacProbe(profile = join(homedir(), "Library", "Application Support", "Codex")) {
  const candidate = apps.find(existsSync);
  if (!candidate) throw Error("未找到 ChatGPT.app 或 Codex.app，请检查 /Applications 或 ~/Applications。");
  const app = realpathSync(candidate);
  try {
    run("/usr/bin/codesign", ["--verify", "-R=" + requirement, app]);
  } catch {
    throw Error("无法验证 OpenAI 应用签名。请使用官方 Electron 版 ChatGPT 或 Codex。");
  }
  const name = run("/usr/bin/plutil", [
    "-extract", "CFBundleExecutable", "raw", "-o", "-", join(app, "Contents", "Info.plist"),
  ]).trim();
  if (!["ChatGPT", "Codex"].includes(name)) throw Error("不支持此客户端的主程序。");
  const executable = join(app, "Contents", "MacOS", name);
  const file = join(profile, "DevToolsActivePort");

  return function probe(action = "check") {
    const pids = mainPids(run("/bin/ps", ["-xww", "-o", "pid=,comm="]), executable);
    if (pids.length) {
      const endpoint = readEndpoint(file);
      if (endpoint && verifyListener(pids, endpoint.port)) {
        if (action === "start") run("/usr/bin/open", ["-a", app]);
        return endpoint.port + " " + endpoint.path;
      }
      return "running";
    }
    if (action !== "start") return "closed";
    run("/usr/bin/open", ["-a", app, "--args", "--remote-debugging-port=0", "--remote-debugging-address=127.0.0.1"]);
    return "starting";
  };
}
