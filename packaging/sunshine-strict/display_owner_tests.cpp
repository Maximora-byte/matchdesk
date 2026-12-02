#include "matchdesk_display_owner.h"
#include <sddl.h>

#include <array>
#include <cassert>
#include <iostream>

int wmain(int argc, wchar_t *argv[]) {
  using matchdesk_display_owner::lease;
  if (argc == 3) {
    const std::wstring_view action(argv[1]);
    const auto child = lease::open(argv[2], false);
    if ((action != L"--claim" && action != L"--hold") || !child || !child->claim()) {
      ExitProcess(1);
    }
    if (action == L"--hold") {
      std::cout << "HELD" << std::endl;
      std::cin.get();
    }
    ExitProcess(0);
  }

  const auto check_acl = [](const wchar_t *sddl, bool permitted) {
    PSECURITY_DESCRIPTOR descriptor {};
    assert(ConvertStringSecurityDescriptorToSecurityDescriptorW(sddl, SDDL_REVISION_1, &descriptor, nullptr));
    PSID owner {};
    BOOL defaulted {}, present {};
    PACL dacl {};
    assert(GetSecurityDescriptorOwner(descriptor, &owner, &defaulted));
    assert(GetSecurityDescriptorDacl(descriptor, &present, &dacl, &defaulted));
    assert(matchdesk_display_owner::trusted_acl(descriptor, owner, dacl) == permitted);
    LocalFree(descriptor);
  };
  check_acl(L"O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)", true);
  check_acl(L"O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;WD)", false);
  check_acl(L"O:WDG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)", false);

  std::array<wchar_t, MAX_PATH> scratch_path {};
  const auto temporary = std::filesystem::temp_directory_path();
  assert(GetTempFileNameW(temporary.c_str(), L"mdo", 0, scratch_path.data()));
  assert(DeleteFileW(scratch_path.data()));
  assert(CreateDirectoryW(scratch_path.data(), nullptr));
  const std::filesystem::path scope(scratch_path.data());

  std::array<wchar_t, MAX_PATH> executable {};
  assert(GetModuleFileNameW(nullptr, executable.data(), static_cast<DWORD>(executable.size())));
  const auto run_child = [&] {
    std::wstring command = L"\"" + std::wstring(executable.data()) + L"\" --claim \"" + scope.native() + L"\"";
    STARTUPINFOW startup {};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION process {};
    assert(CreateProcessW(executable.data(), command.data(), nullptr, nullptr, FALSE, 0, nullptr, nullptr, &startup, &process));
    assert(WaitForSingleObject(process.hProcess, 5000) == WAIT_OBJECT_0);
    DWORD exit_code {};
    assert(GetExitCodeProcess(process.hProcess, &exit_code));
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    return exit_code;
  };

  auto first = lease::open(scope, false);
  assert(first);
  assert(run_child() == 1);
  first.reset();
  assert(run_child() == 0);  // ExitProcess skips object destruction and leaves a durable owner.

  auto recovery = lease::open(scope, false);
  assert(recovery && recovery->has_record());
  assert(!recovery->claim());
  assert(recovery->clear_after_restore());  // Crash after publishing ownership and before writing a snapshot.
  recovery.reset();

  auto next = lease::open(scope, false);
  assert(next && next->claim());
  display_device::FileSettingsPersistence snapshot(next->snapshot_path(), true);
  assert(snapshot.store({1}));
  assert(!next->clear_after_restore());
  assert(snapshot.clear());
  next.reset();  // Crash after removing the restored snapshot and before clearing ownership.

  recovery = lease::open(scope, false);
  assert(recovery && recovery->has_record());
  assert(recovery->clear_after_restore());
  recovery.reset();

  auto live_after_restore = lease::open(scope, false);
  assert(live_after_restore && live_after_restore->claim());
  assert(live_after_restore->clear_after_restore());
  if (run_child() != 0) {
    return 42;  // An idle live producer must no longer reserve the physical display.
  }
  assert(!live_after_restore->claim());
  recovery = lease::open(scope, false);
  assert(recovery && recovery->has_record());
  assert(recovery->clear_after_restore());

  assert(snapshot.store({1}));
  assert(!lease::open(scope, false));  // A snapshot without an owner is never replayed.
  assert(snapshot.clear());

  display_device::FileSettingsPersistence foreign(scope / L"console.owner", true);
  const std::string_view foreign_record = "matchdesk-display-owner-v1\nrustdesk\n";
  assert(foreign.store({foreign_record.begin(), foreign_record.end()}));
  assert(!lease::open(scope, false));
  assert(foreign.clear());

  assert(std::filesystem::remove(scope / L"console.lock"));
  display_device::FileSettingsPersistence fake_lock_target(scope / L"other.file", true);
  assert(fake_lock_target.store({1}));
  assert(CreateHardLinkW((scope / L"console.lock").c_str(), (scope / L"other.file").c_str(), nullptr));
  assert(!lease::open(scope, false));
  assert(std::filesystem::remove(scope / L"console.lock"));
  assert(fake_lock_target.clear());
  assert(std::filesystem::remove(scope));
  return 0;
}
