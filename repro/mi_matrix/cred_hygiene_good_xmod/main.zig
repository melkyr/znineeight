// cred_hygiene_good_xmod — positive control for
// scripts/check_credential_hygiene.sh. The help text is a string literal
// (exempt) and flood_tokens is the IRC flood counter, not a credential.
const std = @import("std");

pub fn main() void {
    std.io.print("help: password/token are never printed\n");
    var flood_tokens: i32 = 5;
    std.io.printInt(flood_tokens);
    std.io.writeByte('\n');
}
