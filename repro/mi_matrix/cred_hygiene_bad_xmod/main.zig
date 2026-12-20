// cred_hygiene_bad_xmod — negative control for
// scripts/check_credential_hygiene.sh. It deliberately logs credential
// identifiers, so the credential-hygiene gate must reject this directory.
const std = @import("std");

const password = "hunter2";
const api_key = "not-a-real-key";

pub fn main() void {
    std.io.write(password);
    std.io.writeByte(' ');
    std.io.write(api_key);
    std.io.writeByte('\n');
}
