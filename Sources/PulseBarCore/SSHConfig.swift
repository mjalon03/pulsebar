import Foundation

public enum SSHConfig {
    public static func defaultConfigURL() -> URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".ssh/config")
    }

    public static func loadHosts(from url: URL = defaultConfigURL()) -> [SSHHost] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return parse(text)
    }

    public static func parse(_ text: String) -> [SSHHost] {
        var hosts: [SSHHost] = []
        var currentAliases: [String] = []
        var hostname: String?
        var user: String?
        var port: Int?
        var identityFile: String?
        var inMatch = false

        func flush() {
            defer {
                currentAliases = []
                hostname = nil
                user = nil
                port = nil
                identityFile = nil
            }
            for alias in currentAliases {
                guard isSafeToken(alias) else { continue }
                let resolvedHost = hostname ?? alias
                guard isSafeHost(resolvedHost) else { continue }
                if let user, !isSafeToken(user) { continue }
                hosts.append(
                    SSHHost(
                        alias: alias,
                        hostname: resolvedHost,
                        user: user,
                        port: port,
                        identityFile: identityFile
                    )
                )
            }
        }

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = stripComment(String(rawLine)).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard let keyword = parts.first?.lowercased() else { continue }
            let values = Array(parts.dropFirst())

            if keyword == "host" {
                flush()
                inMatch = false
                currentAliases = values.filter { !$0.contains("*") && !$0.contains("?") && !$0.contains("!") }
                continue
            }
            if keyword == "match" {
                flush()
                inMatch = true
                continue
            }
            if inMatch || currentAliases.isEmpty { continue }

            switch keyword {
            case "hostname":
                hostname = values.first
            case "user":
                user = values.first
            case "port":
                if let raw = values.first, let parsed = Int(raw), (1...65535).contains(parsed) {
                    port = parsed
                }
            case "identityfile":
                identityFile = values.first
            default:
                break
            }
        }
        flush()

        var seen = Set<String>()
        return hosts.filter { seen.insert($0.alias).inserted }
    }

    public static func isSafeToken(_ value: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        return !value.isEmpty && value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    public static func isSafeHost(_ value: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-:"))
        return !value.isEmpty && value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func stripComment(_ line: String) -> String {
        guard let index = line.firstIndex(of: "#") else { return line }
        return String(line[..<index])
    }
}

public enum SSHSampler {
    public static let remoteScript = #"""
set -eu
os=$(uname -s)
sample_linux() {
  host=$(hostname 2>/dev/null || echo unknown)
  cpu_line() { awk '/^cpu / { idle=$5+$6; total=0; for (i=2; i<=NF; i++) total+=$i; print total, idle }' /proc/stat; }
  net_line() { awk 'NR>2 && $1 !~ /lo:/ { gsub(":", "", $1); rx+=$2; tx+=$10 } END { print rx+0, tx+0 }' /proc/net/dev; }
  set -- $(cpu_line)
  t1=$1; i1=$2
  set -- $(net_line)
  rx1=$1; tx1=$2
  sleep 0.4
  set -- $(cpu_line)
  t2=$1; i2=$2
  set -- $(net_line)
  rx2=$1; tx2=$2
  dt=$((t2 - t1))
  di=$((i2 - i1))
  if [ "$dt" -gt 0 ]; then
    cpu=$(awk -v dt="$dt" -v di="$di" 'BEGIN { printf "%.1f", (1 - di / dt) * 100 }')
  else
    cpu=0
  fi
  mem=$(awk '/MemTotal:/ { total=$2 } /MemAvailable:/ { avail=$2 } END { printf "%d %d", (total-avail)*1024, total*1024 }' /proc/meminfo)
  load=$(awk '{ print $1, $2, $3 }' /proc/loadavg)
  echo "HOST $host"
  echo "CPU $cpu"
  echo "MEM $mem"
  echo "LOAD $load"
  drx=$((rx2 - rx1)); dtx=$((tx2 - tx1))
  if [ "$drx" -lt 0 ]; then drx=0; fi
  if [ "$dtx" -lt 0 ]; then dtx=0; fi
  echo "NET $drx $dtx 0.4"
  df -kP -x tmpfs -x devtmpfs -x squashfs -x overlay 2>/dev/null | awk 'NR>1 { gsub("%","",$5); used=$3*1024; total=$2*1024; print "DISK", $6, used, total }'
}
sample_darwin() {
  host=$(hostname 2>/dev/null || scutil --get LocalHostName 2>/dev/null || echo unknown)
  cpu=$(top -l 2 -n 0 -s 1 | awk '/CPU usage/ { idle=$7 } END { gsub("%","",idle); printf "%.1f", 100-idle }')
  mem=$(sysctl -n hw.memsize)
  used=$(vm_stat | awk -v page=$(pagesize) '
    /page size of/ { next }
    /Pages active/ { active=$3 }
    /Pages wired/ { wired=$4 }
    /Pages occupied by compressor/ { comp=$5 }
    END { gsub("\\.","",active); gsub("\\.","",wired); gsub("\\.","",comp); print (active+wired+comp)*page }
  ')
  load=$(sysctl -n vm.loadavg | awk '{ print $2, $3, $4 }')
  echo "HOST $host"
  echo "CPU ${cpu:-0}"
  echo "MEM ${used:-0} ${mem:-0}"
  echo "LOAD $load"
  echo "NET 0 0 1"
  df -kP | awk 'NR>1 && $1 !~ /devfs|map/ { print "DISK", $6, $3*1024, $2*1024 }'
}
if [ "$os" = "Linux" ]; then
  sample_linux
elif [ "$os" = "Darwin" ]; then
  sample_darwin
else
  echo "ERROR unsupported operating system $os"
  exit 2
fi
"""#

    public static func sample(host: SSHHost) -> SSHServerSnapshot {
        guard SSHConfig.isSafeToken(host.alias), SSHConfig.isSafeHost(host.hostname) else {
            return SSHServerSnapshot(alias: host.alias, hostname: host.hostname, reachable: false, error: "Host name is not valid")
        }
        if let user = host.user, !SSHConfig.isSafeToken(user) {
            return SSHServerSnapshot(alias: host.alias, hostname: host.hostname, reachable: false, error: "User name is not valid")
        }
        guard let ssh = CommandRunner.findExecutable("ssh") ?? (FileManager.default.isExecutableFile(atPath: "/usr/bin/ssh") ? "/usr/bin/ssh" : nil) else {
            return SSHServerSnapshot(alias: host.alias, hostname: host.hostname, reachable: false, error: "ssh is not available")
        }

        var arguments = [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=4",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "NumberOfPasswordPrompts=0",
        ]
        if let port = host.port {
            arguments += ["-p", String(port)]
        }
        if let identity = host.identityFile, identity.hasPrefix("/") || identity.hasPrefix("~") {
            let expanded = (identity as NSString).expandingTildeInPath
            if expanded.rangeOfCharacter(from: CharacterSet(charactersIn: "\n\r")) == nil {
                arguments += ["-i", expanded]
            }
        }
        arguments += [host.destination, "sh", "-s"]

        do {
            let result = try CommandRunner.run(executable: ssh, arguments: arguments, stdin: remoteScript, timeout: 10)
            if !result.succeeded {
                let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return SSHServerSnapshot(
                    alias: host.alias,
                    hostname: host.hostname,
                    reachable: false,
                    error: message.isEmpty ? "SSH exited with status \(result.status)" : shortError(message)
                )
            }
            return parse(output: result.stdout, host: host)
        } catch {
            return SSHServerSnapshot(alias: host.alias, hostname: host.hostname, reachable: false, error: error.localizedDescription)
        }
    }

    public static func parse(output: String, host: SSHHost) -> SSHServerSnapshot {
        var snapshot = SSHServerSnapshot(alias: host.alias, hostname: host.hostname, reachable: true, sampledAt: Date())
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let parts = rawLine.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard let kind = parts.first else { continue }
            switch kind {
            case "HOST" where parts.count >= 2:
                snapshot.remoteHostname = parts[1]
            case "CPU" where parts.count >= 2:
                snapshot.cpuPercent = Double(parts[1])
            case "MEM" where parts.count >= 3:
                snapshot.memoryUsedBytes = UInt64(parts[1])
                snapshot.memoryTotalBytes = UInt64(parts[2])
            case "LOAD" where parts.count >= 4:
                snapshot.load1 = Double(parts[1])
                snapshot.load5 = Double(parts[2])
                snapshot.load15 = Double(parts[3])
            case "NET" where parts.count >= 4:
                let interval = Double(parts[3]) ?? 1
                if interval > 0 {
                    snapshot.downloadBytesPerSecond = (Double(parts[1]) ?? 0) / interval
                    snapshot.uploadBytesPerSecond = (Double(parts[2]) ?? 0) / interval
                }
            case "DISK" where parts.count >= 4:
                let mount = parts[1]
                if let used = UInt64(parts[2]), let total = UInt64(parts[3]), total > 0 {
                    snapshot.disks.append(RemoteDisk(mount: mount, usedBytes: used, totalBytes: total))
                }
            case "ERROR":
                snapshot.reachable = false
                snapshot.error = parts.dropFirst().joined(separator: " ")
            default:
                break
            }
        }
        if snapshot.cpuPercent == nil && snapshot.error == nil {
            snapshot.reachable = false
            snapshot.error = "Remote sample did not return CPU usage"
        }
        return snapshot
    }

    private static func shortError(_ message: String) -> String {
        let line = message.split(whereSeparator: \.isNewline).last.map(String.init) ?? message
        if line.count > 180 {
            return String(line.prefix(180))
        }
        return line
    }
}
