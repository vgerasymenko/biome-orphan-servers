# One `lsp-proxy` whose processes may use only a small share of the CPU, so its server starts slowly. Counts the servers it
# starts and those left after it ends. The cap (a Windows job object) covers this script and its children alone.
# Usage: ./slow-start.ps1 [-Exe <biome.exe>] [-Percent 0.3] [-Rounds 3]. Lower the percentage if only one server starts.
param([string]$Exe = "$PSScriptRoot\node_modules\@biomejs\cli-win32-x64\biome.exe", [double]$Percent = 0.3, [int]$Rounds = 3)
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class J { [DllImport("kernel32.dll", CharSet=CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr a, string n);
[DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr j, IntPtr p);
[DllImport("kernel32.dll", SetLastError=true)] static extern bool SetInformationJobObject(IntPtr j, int c, ref R i, int l);
[StructLayout(LayoutKind.Sequential)] public struct R { public uint Flags; public uint Rate; }
static IntPtr job; public static void Make(){ job = CreateJobObject(IntPtr.Zero, null); }
public static bool Cap(uint rate){ var r = new R { Flags = rate == 0 ? 0u : 5u, Rate = rate }; return SetInformationJobObject(job, 15, ref r, 8); }
public static bool Add(IntPtr p){ return AssignProcessToJobObject(job, p); } }
"@
$name = [IO.Path]::GetFileName($Exe)
function Servers { @(Get-CimInstance Win32_Process -Filter "Name='$name'" | ? CommandLine -match '__run_server') }
function Frame($o) { $s = $o | ConvertTo-Json -Compress -Depth 5; "Content-Length: $([Text.Encoding]::UTF8.GetByteCount($s))`r`n`r`n$s" }
[J]::Make()
1..$Rounds | % {
  $i = [Diagnostics.ProcessStartInfo]::new($Exe, 'lsp-proxy'); $i.UseShellExecute = $false; $i.CreateNoWindow = $true; $i.RedirectStandardInput = $true; $i.RedirectStandardOutput = $true
  $old = @((Servers).ProcessId); if (-not [J]::Cap([uint32]($Percent * 100))) { throw "could not limit the CPU" }; $p = [Diagnostics.Process]::Start($i); if (-not [J]::Add($p.Handle)) { $p.Kill(); throw "could not limit the launcher" }
  $p.StandardInput.Write((Frame @{ jsonrpc = '2.0'; id = 1; method = 'initialize'; params = @{ processId = $PID; rootUri = $null; capabilities = @{} } })); $p.StandardInput.Flush()
  $r = $p.StandardOutput.ReadLineAsync(); $seen = @{}; $end = (Get-Date).AddSeconds(20)
  while (-not $r.IsCompleted -and (Get-Date) -lt $end) { Servers | ? ParentProcessId -eq $p.Id | % { $seen[$_.ProcessId] = 1 }; Start-Sleep -Milliseconds 100 }
  $got = $r.IsCompleted; Servers | ? ParentProcessId -eq $p.Id | % { $seen[$_.ProcessId] = 1 }; [void][J]::Cap(0); Start-Sleep 1
  $made = @(Servers | ? ParentProcessId -eq $p.Id).Count
  $p.StandardInput.Write((Frame @{ jsonrpc = '2.0'; id = 2; method = 'shutdown' })); $p.StandardInput.Flush(); Start-Sleep -Milliseconds 300
  $p.StandardInput.Write((Frame @{ jsonrpc = '2.0'; method = 'exit' })); $p.StandardInput.Close(); $null = $p.WaitForExit(4000); Start-Sleep 3
  $left = @(Servers | ? { $_.ProcessId -notin $old })
  "round ${_}: launcher answered $got, servers started at least $($seen.Count), running while open $made, left after it ended $($left.Count)"
  $left | % { Stop-Process -Id $_.ProcessId -Force }
}
