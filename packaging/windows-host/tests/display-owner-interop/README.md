# Windows display ownership interoperability

The harness imports the RustDesk owner module directly. Its Sunshine test executable comes from the exact MatchDesk contract revision and pinned libdisplaydevice source in the Windows privacy workflow.

The test holds the real Windows lock in each process, confirms error 32 while the other process owns the handle, and checks that both sides reject the other's persisted record after release. The RustDesk publication step uses its production atomic writer. The Sunshine fixture uses its production lease implementation with permission checks bypassed only in the test entry point, because ordinary CI processes run as neither the production LocalSystem account nor the active physical console host.

The test writes only to a newly created temporary directory. The fixture never creates ProgramData state, changes installed services, adjusts ACL defaults, or calls display mutation APIs.

To rerun with a built `display-owner-tests.exe`, set `MATCHDESK_SUNSHINE_OWNER_TEST_EXE` to its absolute path and run:

```powershell
cargo test --locked --manifest-path packaging/windows-host/tests/display-owner-interop/Cargo.toml -- --include-ignored
```
