> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_xml_fuzz_xmod

Provenance: locally authored deterministic PRNG corpus (LCG seed fixed in the
fixture; no external mutator or suite copied). Run under `-fsafe` by the safe
runner: raw random byte strings plus XML-ish prefixes with random chunking.
Asserts no trap/crash, feed/finish never return `none`, sticky terminal states
with stable `errorCode`, and idempotent EOF. Expected stdout: `xml fuzz ok\n`,
exit code 0.
