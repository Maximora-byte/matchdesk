#include "matchdesk_trial_host.h"

#include <cassert>

int main() {
  using namespace matchdesk_trial_host;
  const auto digest = std::string("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
  const auto approval = std::string(approval_header) + digest + "\n";
  assert(approved_hash(approval) == digest);
  assert(!approved_hash(digest));
  assert(!approved_hash(std::string(approval_header) + std::string(64, 'G') + "\n"));
  assert(!approved_hash(approval + "\n"));
  assert(!approved_hash(approval.substr(0, approval.size() - 1)));
  const auto host = parse_capability("matchdesk-display-owner-v1-host\n123\n456789000\n");
  assert(host && host->pid == 123 && host->created == 456789000);
  assert(!parse_capability("matchdesk-display-owner-v1-host\n0\n456789000\n"));
  assert(!parse_capability("matchdesk-display-owner-v1-host\n123\n456789000extra\n"));
  assert(!parse_capability("matchdesk-display-owner-v1-host\n123\n18446744073709551616\n"));

  const auto temporary = std::filesystem::temp_directory_path();
  assert(!service_pid(temporary / L"unapproved-MatchDesk.exe"));
  std::array<wchar_t, MAX_PATH> current_image {};
  DWORD current_session {};
  FILETIME current_time {};
  assert(GetModuleFileNameW(nullptr, current_image.data(), static_cast<DWORD>(current_image.size())));
  assert(ProcessIdToSessionId(GetCurrentProcessId(), &current_session));
  GetSystemTimeAsFileTime(&current_time);
  assert(!matching_process(GetCurrentProcessId(), current_session, current_image.data(), file_time(current_time) + 10000000));
  std::array<wchar_t, MAX_PATH> path {};
  assert(GetTempFileNameW(temporary.c_str(), L"mdt", 0, path.data()));
  {
    file_handle file(CreateFileW(path.data(), GENERIC_READ | GENERIC_WRITE, 0,
                                 nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr), CloseHandle);
    assert(file.get() != INVALID_HANDLE_VALUE);
    DWORD length {};
    assert(WriteFile(file.get(), "abc", 3, &length, nullptr) && length == 3);
    LARGE_INTEGER start {};
    assert(SetFilePointerEx(file.get(), start, nullptr, FILE_BEGIN));
    assert(sha256(file.get()) == digest);
  }
  assert(DeleteFileW(path.data()));
}
