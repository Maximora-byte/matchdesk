#pragma once

#ifdef _WIN32

#include <winsock2.h>
#include <windows.h>
#include <aclapi.h>
#include <shlobj.h>

#include <algorithm>
#include <filesystem>
#include <memory>
#include <mutex>
#include <string_view>
#include <vector>

#include "display_device/file_settings_persistence.h"

namespace matchdesk_display_owner {
  using path = std::filesystem::path;
  constexpr std::string_view sunshine_record = "matchdesk-display-owner-v1\nsunshine\n";

  inline bool trusted_sid(PSID sid) {
    return sid && (IsWellKnownSid(sid, WinLocalSystemSid) || IsWellKnownSid(sid, WinBuiltinAdministratorsSid));
  }

  inline bool trusted_acl(PSECURITY_DESCRIPTOR descriptor, PSID owner, PACL dacl, bool require_protected = true) {
    SECURITY_DESCRIPTOR_CONTROL control {};
    DWORD revision {};
    if (!trusted_sid(owner) || !dacl || !GetSecurityDescriptorControl(descriptor, &control, &revision) ||
        (require_protected && !(control & SE_DACL_PROTECTED))) {
      return false;
    }
    for (DWORD i = 0; i < dacl->AceCount; ++i) {
      void *raw {};
      if (!GetAce(dacl, i, &raw) || static_cast<ACE_HEADER *>(raw)->AceType != ACCESS_ALLOWED_ACE_TYPE ||
          !trusted_sid(&static_cast<ACCESS_ALLOWED_ACE *>(raw)->SidStart)) {
        return false;
      }
    }
    return dacl->AceCount > 0;
  }

  inline bool trusted_handle_acl(HANDLE handle, bool require_protected) {
    PSID owner {};
    PACL dacl {};
    PSECURITY_DESCRIPTOR descriptor {};
    const bool secure = GetSecurityInfo(handle, SE_FILE_OBJECT, OWNER_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION,
                                        &owner, nullptr, &dacl, nullptr, &descriptor) == ERROR_SUCCESS &&
                        trusted_acl(descriptor, owner, dacl, require_protected);
    if (descriptor) {
      LocalFree(descriptor);
    }
    return secure;
  }

  inline bool regular_single_link_file(HANDLE handle) {
    BY_HANDLE_FILE_INFORMATION info {};
    return GetFileInformationByHandle(handle, &info) && info.nNumberOfLinks == 1 &&
           !(info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT));
  }

  inline bool secure_directory(const path &directory) {
    const auto handle = CreateFileW(directory.c_str(), READ_CONTROL, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                    nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (handle == INVALID_HANDLE_VALUE) {
      return false;
    }
    BY_HANDLE_FILE_INFORMATION info {};
    const bool secure = GetFileInformationByHandle(handle, &info) &&
                        (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) &&
                        !(info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) &&
                        trusted_handle_acl(handle, true);
    CloseHandle(handle);
    return secure;
  }

  inline bool system_on_console() {
    const DWORD console = WTSGetActiveConsoleSessionId();
    DWORD session {};
    if (console == 0xffffffff || !ProcessIdToSessionId(GetCurrentProcessId(), &session) || session != console) {
      return false;
    }
    HANDLE token {};
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
      return false;
    }
    DWORD size {};
    GetTokenInformation(token, TokenUser, nullptr, 0, &size);
    std::vector<std::uint8_t> storage(size);
    const bool system = size && GetTokenInformation(token, TokenUser, storage.data(), size, &size) &&
                        IsWellKnownSid(reinterpret_cast<const TOKEN_USER *>(storage.data())->User.Sid, WinLocalSystemSid);
    CloseHandle(token);
    return system;
  }

  inline path secure_console_directory() {
    if (!system_on_console()) {
      return {};
    }
    PWSTR known_folder {};
    if (FAILED(SHGetKnownFolderPath(FOLDERID_ProgramData, KF_FLAG_DEFAULT, nullptr, &known_folder))) {
      return {};
    }
    const path base(known_folder);
    CoTaskMemFree(known_folder);
    const DWORD attributes = GetFileAttributesW(base.c_str());
    if (base.parent_path() != base.root_path() || GetDriveTypeW(base.root_path().c_str()) != DRIVE_FIXED ||
        attributes == INVALID_FILE_ATTRIBUTES ||
        !(attributes & FILE_ATTRIBUTE_DIRECTORY) || (attributes & FILE_ATTRIBUTE_REPARSE_POINT)) {
      return {};
    }
    const path scope = base / L"MatchDeskDisplayRecovery";
    return secure_directory(scope) ? scope : path {};
  }

  enum class file_state { absent, regular, rejected };

  inline file_state inspect_file(const path &file) {
    const DWORD attributes = GetFileAttributesW(file.c_str());
    if (attributes == INVALID_FILE_ATTRIBUTES) {
      return GetLastError() == ERROR_FILE_NOT_FOUND ? file_state::absent : file_state::rejected;
    }
    return (attributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) ? file_state::rejected : file_state::regular;
  }

  inline bool secure_state_file(const path &file) {
    const auto handle = CreateFileW(file.c_str(), READ_CONTROL | FILE_READ_ATTRIBUTES, FILE_SHARE_READ,
                                    nullptr, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (handle == INVALID_HANDLE_VALUE) {
      return false;
    }
    const bool secure = regular_single_link_file(handle) && trusted_handle_acl(handle, false);
    CloseHandle(handle);
    return secure;
  }

  class lease {
  public:
    static std::shared_ptr<lease> open(const path &directory, bool require_trusted_files = true) {
      if (directory.empty() || (require_trusted_files && !secure_directory(directory))) {
        return {};
      }
      const auto lock_path = directory / L"console.lock";
      const auto handle = CreateFileW(lock_path.c_str(), GENERIC_READ | GENERIC_WRITE, 0,
                                      nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
      if (handle == INVALID_HANDLE_VALUE) {
        return {};
      }
      auto owner = std::shared_ptr<lease>(new lease(handle, directory));
      if (!regular_single_link_file(handle) ||
          (require_trusted_files && !trusted_handle_acl(handle, false)) || !owner->load(require_trusted_files)) {
        return {};
      }
      return owner;
    }

    ~lease() {
      if (handle_ != INVALID_HANDLE_VALUE) {
        CloseHandle(handle_);
      }
    }

    lease(const lease &) = delete;
    lease &operator=(const lease &) = delete;

    bool claim() {
      std::lock_guard lock(mutex_);
      if (handle_ == INVALID_HANDLE_VALUE || !snapshot_absent() || owned_ || !owner_record_.store({sunshine_record.begin(), sunshine_record.end()})) {
        return false;
      }
      owned_ = true;
      return true;
    }

    bool clear_after_restore() {
      std::lock_guard lock(mutex_);
      if (handle_ == INVALID_HANDLE_VALUE || !owned_ || !snapshot_absent() || !owner_record_.clear()) {
        return false;
      }
      owned_ = false;
      CloseHandle(handle_);
      handle_ = INVALID_HANDLE_VALUE;
      return true;
    }

    bool has_record() const {
      std::lock_guard lock(mutex_);
      return owned_;
    }

    const path &snapshot_path() const {
      return snapshot_path_;
    }

  private:
    lease(HANDLE handle, const path &directory):
        handle_(handle),
        owner_path_(directory / L"console.owner"),
        snapshot_path_(directory / L"sunshine.state"),
        owner_record_(owner_path_, true) {}

    bool snapshot_absent() const {
      return inspect_file(snapshot_path_) == file_state::absent;
    }

    bool load(bool require_trusted_files) {
      const auto owner_file = inspect_file(owner_path_);
      const auto snapshot = inspect_file(snapshot_path_);
      if (owner_file == file_state::rejected || snapshot == file_state::rejected) {
        return false;
      }
      if (owner_file == file_state::absent) {
        return snapshot == file_state::absent;
      }
      if (require_trusted_files && (!secure_state_file(owner_path_) ||
          (snapshot == file_state::regular && !secure_state_file(snapshot_path_)))) {
        return false;
      }
      std::error_code error;
      const auto size = std::filesystem::file_size(owner_path_, error);
      if (error || size != sunshine_record.size()) {
        return false;
      }
      const auto data = owner_record_.load();
      owned_ = data && std::ranges::equal(*data, sunshine_record);
      return owned_;
    }

    mutable std::mutex mutex_;
    HANDLE handle_;
    path owner_path_;
    path snapshot_path_;
    display_device::FileSettingsPersistence owner_record_;
    bool owned_ {};
  };
}
#endif
