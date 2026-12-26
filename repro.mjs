// Windows only. npm install, then: node repro.mjs [watcher-kind]
// To test a build of your own: set BIOME_EXE to its biome.exe.
// Starts two `biome lsp-proxy` at the same moment, as two editor windows do, ends both sessions properly
// (shutdown, exit), and lists the `__run_server` processes that are still alive 5 seconds later.
import { execFileSync, spawn } from "node:child_process";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const biome =
	process.env.BIOME_EXE ??
	createRequire(require.resolve("@biomejs/biome/package.json")).resolve(
		`@biomejs/cli-win32-${process.arch}/biome.exe`,
	);
const kind = process.argv[2] ?? "recommended";
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const message = (body) => {
	const text = JSON.stringify({ jsonrpc: "2.0", ...body });
	return `Content-Length: ${Buffer.byteLength(text)}\r\n\r\n${text}`;
};
const servers = () =>
	JSON.parse(
		execFileSync(
			"powershell.exe",
			[
				"-NoProfile",
				"-Command",
				"ConvertTo-Json -Compress @(Get-CimInstance Win32_Process -Filter \"Name='biome.exe'\" | Where-Object CommandLine -match '__run_server' | Select-Object ProcessId, ParentProcessId)",
			],
			{ encoding: "utf8" },
		),
	);

const before = new Set(servers().map((s) => s.ProcessId));
if (before.size)
	console.log(
		`note: ${before.size} server(s) already running; close your editors first`,
	);

const proxies = [1, 2].map(() =>
	spawn(biome, ["lsp-proxy", `--watcher-kind=${kind}`], {
		stdio: ["pipe", "ignore", "ignore"],
		windowsHide: true,
	}),
);
const initialize = {
	id: 1,
	method: "initialize",
	params: { processId: process.pid, rootUri: null, capabilities: {} },
};
for (const proxy of proxies) proxy.stdin.write(message(initialize));
await sleep(2500);
for (const proxy of proxies) {
	proxy.stdin.write(message({ id: 2, method: "shutdown" }));
	await sleep(200);
	proxy.stdin.write(message({ method: "exit" }));
	proxy.stdin.end();
}
await sleep(5000);

const left = servers().filter((s) => !before.has(s.ProcessId));
console.log(
	`watcher ${kind}: proxies exited ${proxies.every((p) => p.exitCode !== null)}, servers still running: ${left.length}`,
);
for (const s of left) {
	console.log(
		`  pid ${s.ProcessId}, started by proxy ${s.ParentProcessId} (gone)`,
	);
	process.kill(s.ProcessId); // only the ones this script started
}
