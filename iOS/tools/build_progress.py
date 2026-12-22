#!/usr/bin/env python3
"""Turn raw xcodebuild output on stdin into a readable view of what is compiling now.

Usage: xcodebuild ... 2>&1 | build_progress.py RAW_LOG
The untouched output goes to RAW_LOG. Release modules compile as one silent compiler call (the app's takes
over ten minutes), so what is still running is repeated every 30 seconds.
"""

import os
import re
import sys
import threading
import time

TARGET = re.compile(r"\(in target '([^']+)' from project '[^']+'\)$")
SWIFT_START = re.compile(r"SwiftCompile \S+ \S+ Compiling\\ (.+?\.swift) /")
SWIFT_FILE_DONE = re.compile(r"SwiftCompile \S+ \S+ /.*?\.swift \(in target")
SWIFT_DONE = re.compile(r"SwiftCompile \S+ \S+ \(in target")
CLANG_SOURCE = re.compile(r"CompileC \S+ .*?([^/]+\.(?:c|cc|cpp|m|mm|S)) normal ")
DIAGNOSTIC = re.compile(r"(^|: )(fatal )?(error|warning): |^Undefined symbols")
STEPS = {
    "Resolve Package Graph": "Resolving Swift packages",
    "Ld ": "Linking",
    "CompileAssetCatalog": "Compiling asset catalog",
    "ExtractAppIntentsMetadata ": "Extracting App Intents metadata",
    "GenerateDSYMFile ": "Generating debug symbols",
}


def clock(seconds):
    return f"{int(seconds) // 60}m {int(seconds) % 60:02}s"


def swift_files(count):
    return f"{count} Swift file{'' if count == 1 else 's'}"


class Progress:
    def __init__(self):
        self.began = self.last_print = time.monotonic()
        self.running = {}  # target -> [start time, Swift files left]
        self.modules = {}  # target -> [Swift files, seconds]
        self.step = "Starting xcodebuild"
        self.in_diagnostic = self.in_result = self.failed = False
        self.lock = threading.Lock()

    def say(self, text):
        self.last_print = time.monotonic()
        print(f"[{clock(self.last_print - self.began)}] {text}", flush=True)

    def heartbeat(self):
        while True:
            time.sleep(5)
            with self.lock:
                now = time.monotonic()
                if now - self.last_print < 30:
                    continue
                busy = [f"{t} ({swift_files(left)}, {clock(now - start)} so far)"
                        for t, (start, left) in self.running.items()]
                self.say("… still compiling " + ", ".join(busy) if busy else f"… still running, last step: {self.step}")

    def finish(self, target, count):
        entry = self.running.get(target)
        if not entry:
            return
        entry[1] -= count
        if entry[1] <= 0:
            del self.running[target]
            if self.failed:
                return
            module = self.modules[target]
            module[1] += time.monotonic() - entry[0]
            self.say(f"✓ {target}: {swift_files(module[0])} compiled in {clock(module[1])}")

    def feed(self, line):
        if self.in_result or line.startswith("** BUILD"):
            self.in_result = True
            print(line[:300], flush=True)
            return
        # The source snippet under a diagnostic is indented; commands echoed by xcodebuild follow a blank line.
        indented = line[:1].isspace()
        self.in_diagnostic = self.in_diagnostic if indented else bool(DIAGNOSTIC.search(line))
        if self.in_diagnostic:
            self.failed = self.failed or "error: " in line
            print(line, flush=True)
            return
        match = TARGET.search(line)
        target = match[1] if match else ""
        if match := SWIFT_START.match(line):
            files = match[1].split(",\\ ")
            self.running.setdefault(target, [time.monotonic(), 0])[1] += len(files)
            self.modules.setdefault(target, [0, 0])[0] += len(files)
            self.say(f"▸ {target}: compiling {swift_files(len(files))}")
            print("::group::Files\n" + "\n".join(files) + "\n::endgroup::", flush=True)
        elif SWIFT_FILE_DONE.match(line):
            self.finish(target, 1)
        elif SWIFT_DONE.match(line):
            self.finish(target, sys.maxsize)
        elif match := CLANG_SOURCE.match(line):
            self.say(f"▸ {target}: compiling {match[1]}")
        elif line.startswith("note: Target dependency graph"):
            self.say(line.removeprefix("note: "))
        else:
            for prefix, name in STEPS.items():
                if line.startswith(prefix):
                    self.step = f"{name} {target}".strip()
                    self.say(f"▸ {self.step}")

    def summary(self):
        rows = sorted(self.modules.items(), key=lambda item: -item[1][1])
        table = "".join(f"| {t} | {files} | {clock(seconds)} |\n" for t, (files, seconds) in rows)
        return f"### Compiled modules\n\n| Module | Swift files | Time |\n| --- | ---: | ---: |\n{table}"


def main():
    progress = Progress()
    threading.Thread(target=progress.heartbeat, daemon=True).start()
    with open(sys.argv[1], "w") as raw:
        for line in sys.stdin:
            raw.write(line)
            with progress.lock:
                progress.feed(line.rstrip("\n"))
    if path := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(path, "a") as summary:
            summary.write(progress.summary())


if __name__ == "__main__":
    sys.stdin.reconfigure(errors="replace")
    main()
