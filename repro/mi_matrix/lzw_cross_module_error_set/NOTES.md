> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

zig1 SEGV = CRASH (rc=134). zig0 oracle gcc rc=0.
Root: cross-module error_set causes lowerer SEGV in lowerExprImpl
Severity: CRASH (dump rc>=128) — worse than missing typedef
zig0: emits correct multi-module C, gcc rc=0
