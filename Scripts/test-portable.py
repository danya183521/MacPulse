"""Linux Swift smoke tests. No AppKit, native sampling, UI or signing coverage."""
import re
import subprocess
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
core = root / "Sources/Core"
subprocess.run(["swiftc", "-frontend", "-parse", *root.glob("Sources/*/*.swift"),
                *root.glob("Tests/*.swift")], check=True)

# Keep the real policies, record types and analytics. Strip Apple UI bindings.
parts = [(core / name).read_text() for name in ("Localization.swift", "Metrics.swift", "Diagnostics.swift",
                                                "BatteryAnalytics.swift", "ANEAnalytics.swift")]
parts.append((core / "ProcessMonitoring.swift").read_text().split("final class ProcessSampler")[0])
parts.append((root / "Sources/MacPulse/AlertEngine.swift").read_text().split("@MainActor final")[0])
parts.append((core / "MacHealthEngine.swift").read_text())
parts.append((core / "WidgetSnapshot.swift").read_text().split("    static var fileURL")[0] + "}")
parts.append("extension ProcessInfo { enum ThermalState: Int { case nominal, fair, serious, critical } }")
suites = []
for suite in ["MacHealthEngineTests", "MacPulseTests"]:
    source = (root / f"Tests/{suite}.swift").read_text()
    source = re.sub(r"^    (?:@MainActor )?func test(?:Preferences|Network|Native|WidgetPayload|Actual|ProcessSampler|ANEReading).*?^    }",
                    "", source, flags=re.M | re.S)
    tests = re.findall(r"func (test\w+)\(", source)
    entries = ", ".join(f'("{test}", {suite}.{test})' for test in tests)
    suites.append(f"testCase([{entries}])")
    parts.append(source)
parts.append("XCTMain([" + ", ".join(suites) + "])")
code = re.sub(r"^(?:import (?:AppKit|Darwin|SwiftUI|Combine|UserNotifications)|@testable import MacPulse)$",
              "", "\n".join(parts), flags=re.M)
code = code.replace("@MainActor ", "").replace(": ObservableObject", "").replace("@Published ", "")
with tempfile.TemporaryDirectory() as tmp:
    main = Path(tmp) / "main.swift"
    main.write_text(code)
    binary = Path(tmp) / "portable"
    subprocess.run(["swiftc", "-swift-version", "5", main, "-o", binary], check=True)
    subprocess.run([binary], check=True)
