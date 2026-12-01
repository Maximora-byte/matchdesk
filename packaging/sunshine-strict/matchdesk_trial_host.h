#pragma once

#include "matchdesk_display_owner.h"
#include "matchdesk_strict_display.h"

#ifdef _WIN32

#include <bcrypt.h>
#include <shellapi.h>

#include <array>
#include <charconv>
#include <cstdint>
#include <optional>
#include <string>
#include <type_traits>

namespace matchdesk_trial_host {
  using matchdesk_display_owner::path;
  using file_handle = std::unique_ptr<void, decltype(&CloseHandle)>;
  using service_handle = std::unique_ptr<std::remove_pointer_t<SC_HANDLE>, decltype(&CloseServiceHandle)>;
  constexpr std::string_view approval_header = "matchdesk-display-owner-v1-trial\n";
  constexpr std::string_view capability_header = "matchdesk-display-owner-v1-host\n";

  struct live_capability {
    DWORD pid;
    std::uint64_t created;
  };

  inline std::uint64_t file_time(FILETIME time) {
    return (static_cast<std::uint64_t>(time.dwHighDateTime) << 32) | time.dwLowDateTime;
  }

  inline std::optional<std::string_view> approved_hash(std::string_view record) {
    if (!record.starts_with(approval_header) || !record.ends_with('\n')) {
      return std::nullopt;
    }
    record.remove_prefix(approval_header.size());
    record.remove_suffix(1);
    if (record.size() != 64 || !std::ranges::all_of(record, [](char c) {
          return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f');
        })) {
      return std::nullopt;
    }
    return record;
  }

  inline std::optional<live_capability> parse_capability(std::string_view record) {
    if (!record.starts_with(capability_header) || !record.ends_with('\n')) {
      return std::nullopt;
    }
    record.remove_prefix(capability_header.size());
    record.remove_suffix(1);
    const auto separator = record.find('\n');
    if (separator == std::string_view::npos) {
      return std::nullopt;
    }
    live_capability host {};
    const auto pid_end = record.data() + separator;
    const auto time_end = record.data() + record.size();
    const auto pid = std::from_chars(record.data(), pid_end, host.pid);
    const auto created = std::from_chars(pid_end + 1, time_end, host.created);
    if (pid.ec != std::errc {} || created.ec != std::errc {} || pid.ptr != pid_end ||
        created.ptr != time_end || !host.pid || !host.created) {
      return std::nullopt;
    }
    return host;
  }

  inline bool same_path(std::wstring_view left, std::wstring_view right) {
    return !left.empty() && !right.empty() &&
           CompareStringOrdinal(left.data(), static_cast<int>(left.size()), right.data(),
                                static_cast<int>(right.size()), TRUE) == CSTR_EQUAL;
  }

  inline file_handle open_trusted_file(const path &filename) {
    const auto handle = CreateFileW(filename.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                                    FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    file_handle result(handle == INVALID_HANDLE_VALUE ? nullptr : handle, CloseHandle);
    if (result && (!matchdesk_display_owner::regular_single_link_file(result.get()) ||
                   !matchdesk_display_owner::trusted_handle_acl(result.get(), false))) {
      result.reset();
    }
    return result;
  }

  inline std::optional<std::string> read_record(HANDLE file) {
    std::array<char, 128> bytes {};
    DWORD read {};
    if (!ReadFile(file, bytes.data(), static_cast<DWORD>(bytes.size()), &read, nullptr) || read == bytes.size()) {
      return std::nullopt;
    }
    return std::string(bytes.data(), read);
  }

  inline std::optional<std::string> sha256(HANDLE file) {
    struct bcrypt_handles {
      BCRYPT_ALG_HANDLE algorithm {};
      BCRYPT_HASH_HANDLE hash {};
      ~bcrypt_handles() {
        if (hash) {
          BCryptDestroyHash(hash);
        }
        if (algorithm) {
          BCryptCloseAlgorithmProvider(algorithm, 0);
        }
      }
    } crypto;
    if (BCryptOpenAlgorithmProvider(&crypto.algorithm, BCRYPT_SHA256_ALGORITHM, nullptr, 0) != 0 ||
        BCryptCreateHash(crypto.algorithm, &crypto.hash, nullptr, 0, nullptr, 0, 0) != 0) {
      return std::nullopt;
    }
    std::array<UCHAR, 64 * 1024> chunk {};
    DWORD length {};
    do {
      if (!ReadFile(file, chunk.data(), static_cast<DWORD>(chunk.size()), &length, nullptr) ||
          (length && BCryptHashData(crypto.hash, chunk.data(), length, 0) != 0)) {
        return std::nullopt;
      }
    } while (length);
    std::array<UCHAR, 32> digest {};
    if (BCryptFinishHash(crypto.hash, digest.data(), static_cast<ULONG>(digest.size()), 0) != 0) {
      return std::nullopt;
    }
    constexpr std::string_view digits = "0123456789abcdef";
    std::string result;
    result.reserve(64);
    for (const auto byte : digest) {
      result.push_back(digits[byte >> 4]);
      result.push_back(digits[byte & 0xf]);
    }
    return result;
  }

  inline std::optional<DWORD> service_pid(const path &image) {
    service_handle manager(OpenSCManagerW(nullptr, nullptr, SC_MANAGER_CONNECT), CloseServiceHandle);
    if (!manager) {
      return std::nullopt;
    }
    DWORD pid {};
    for (const auto *name : {L"RustDesk", L"MatchDesk"}) {
      service_handle service(OpenServiceW(manager.get(), name, SERVICE_QUERY_STATUS | SERVICE_QUERY_CONFIG), CloseServiceHandle);
      if (!service) {
        if (GetLastError() != ERROR_SERVICE_DOES_NOT_EXIST) {
          return std::nullopt;
        }
        continue;
      }
      if (pid) {
        return std::nullopt;
      }
      DWORD required {};
      QueryServiceConfigW(service.get(), nullptr, 0, &required);
      if (!required) {
        return std::nullopt;
      }
      std::vector<std::uint8_t> config_bytes(required);
      auto *configuration = reinterpret_cast<QUERY_SERVICE_CONFIGW *>(config_bytes.data());
      if (!QueryServiceConfigW(service.get(), configuration, required, &required) ||
          configuration->dwServiceType != SERVICE_WIN32_OWN_PROCESS) {
        return std::nullopt;
      }
      int count {};
      const auto arguments = CommandLineToArgvW(configuration->lpBinaryPathName, &count);
      if (!arguments) {
        return std::nullopt;
      }
      const bool matches = count == 2 && same_path(arguments[0], image.native()) &&
                           std::wstring_view(arguments[1]) == L"--service";
      LocalFree(arguments);
      if (!matches) {
        return std::nullopt;
      }
      SERVICE_STATUS_PROCESS status {};
      if (!QueryServiceStatusEx(service.get(), SC_STATUS_PROCESS_INFO, reinterpret_cast<LPBYTE>(&status),
                                sizeof(status), &required) || status.dwCurrentState != SERVICE_RUNNING ||
          status.dwProcessId == 0) {
        return std::nullopt;
      }
      pid = status.dwProcessId;
    }
    return pid ? std::make_optional(pid) : std::nullopt;
  }

  inline std::optional<std::uint64_t> matching_process(DWORD pid, DWORD session, const path &image, std::uint64_t approved_at) {
    file_handle process(OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE, FALSE, pid), CloseHandle);
    if (!process || WaitForSingleObject(process.get(), 0) != WAIT_TIMEOUT) {
      return std::nullopt;
    }
    FILETIME created {}, exited {}, kernel {}, user {};
    if (!GetProcessTimes(process.get(), &created, &exited, &kernel, &user) || file_time(created) < approved_at) {
      return std::nullopt;
    }
    std::array<wchar_t, MAX_PATH> process_image {};
    DWORD image_size = static_cast<DWORD>(process_image.size());
    if (!QueryFullProcessImageNameW(process.get(), 0, process_image.data(), &image_size) ||
        !same_path({process_image.data(), image_size}, image.native())) {
      return std::nullopt;
    }

    HANDLE raw_token {};
    if (!OpenProcessToken(process.get(), TOKEN_QUERY, &raw_token)) {
      return std::nullopt;
    }
    file_handle token(raw_token, CloseHandle);
    DWORD required {}, actual_session {};
    if (!GetTokenInformation(token.get(), TokenSessionId, &actual_session, sizeof(actual_session), &required) ||
        actual_session != session) {
      return std::nullopt;
    }
    required = 0;
    GetTokenInformation(token.get(), TokenUser, nullptr, 0, &required);
    std::vector<std::uint8_t> user_bytes(required);
    if (!required || !GetTokenInformation(token.get(), TokenUser, user_bytes.data(), required, &required) ||
        !IsWellKnownSid(reinterpret_cast<const TOKEN_USER *>(user_bytes.data())->User.Sid, WinLocalSystemSid)) {
      return std::nullopt;
    }
    return file_time(created);
  }

  inline bool matching_console_host(const live_capability &host, DWORD service, const path &image, std::uint64_t approved_at) {
    const DWORD session = WTSGetActiveConsoleSessionId();
    if (session == 0xffffffff || host.pid == service ||
        matching_process(host.pid, session, image, approved_at) != host.created) {
      return false;
    }
    const auto raw_snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    file_handle snapshot(raw_snapshot == INVALID_HANDLE_VALUE ? nullptr : raw_snapshot, CloseHandle);
    PROCESSENTRY32W process {};
    process.dwSize = sizeof(process);
    if (!snapshot || !Process32FirstW(snapshot.get(), &process)) {
      return false;
    }
    bool found = false;
    do {
      if (!same_path(process.szExeFile, L"RustDesk.exe") && !same_path(process.szExeFile, L"MatchDesk.exe")) {
        continue;
      }
      if (process.th32ProcessID == host.pid && process.th32ParentProcessID == service) {
        found = true;
      } else if (process.th32ProcessID != service) {
        return false;
      }
    } while (Process32NextW(snapshot.get(), &process));
    return found && GetLastError() == ERROR_NO_MORE_FILES;
  }

  struct approved_image_cache {
    std::mutex mutex;
    file_handle pin {nullptr, CloseHandle};
    std::string hash;
    std::uint64_t approved_at {};
  };

  inline approved_image_cache &image_cache() {
    static approved_image_cache cache;
    return cache;
  }

  inline void release_approved_image() {
    auto &cache = image_cache();
    std::lock_guard lock(cache.mutex);
    cache.pin.reset();
  }

  inline bool same_file(HANDLE left, HANDLE right) {
    BY_HANDLE_FILE_INFORMATION left_info {}, right_info {};
    return GetFileInformationByHandle(left, &left_info) &&
           GetFileInformationByHandle(right, &right_info) &&
           left_info.dwVolumeSerialNumber == right_info.dwVolumeSerialNumber &&
           left_info.nFileIndexHigh == right_info.nFileIndexHigh &&
           left_info.nFileIndexLow == right_info.nFileIndexLow;
  }

  inline bool approved_service_running(const path &scope) {
    const auto approval = open_trusted_file(scope / L"console.trial");
    BY_HANDLE_FILE_INFORMATION approval_info {};
    if (!approval || !GetFileInformationByHandle(approval.get(), &approval_info)) {
      release_approved_image();
      return false;
    }
    const auto approval_record = read_record(approval.get());
    const auto hash = approval_record ? approved_hash(*approval_record) : std::nullopt;
    const auto marker = open_trusted_file(scope / L"console.host");
    const auto marker_record = marker ? read_record(marker.get()) : std::nullopt;
    const auto host = marker_record ? parse_capability(*marker_record) : std::nullopt;
    if (!hash || !host) {
      release_approved_image();
      return false;
    }

    // Pin the approved file against replacement and independently revalidate running processes.
    auto &cache = image_cache();
    std::lock_guard lock(cache.mutex);
    const auto image = scope / L"MatchDesk.exe";
    auto candidate = open_trusted_file(image);
    if (!candidate) {
      cache.pin.reset();
      return false;
    }
    const auto approved_at = file_time(approval_info.ftLastWriteTime);
    if (!cache.pin || cache.hash != *hash || cache.approved_at != approved_at ||
        !same_file(cache.pin.get(), candidate.get())) {
      cache.pin.reset();
      BY_HANDLE_FILE_INFORMATION version {};
      if (!GetFileInformationByHandle(candidate.get(), &version) ||
          file_time(version.ftCreationTime) > approved_at || file_time(version.ftLastWriteTime) > approved_at ||
          sha256(candidate.get()) != *hash) {
        return false;
      }
      cache.pin = std::move(candidate);
      cache.hash = *hash;
      cache.approved_at = approved_at;
    }
    const auto service = service_pid(image);
    return service && matching_process(*service, 0, image, approved_at) &&
           matching_console_host(*host, *service, image, approved_at);
  }

  inline bool managed_host_allowed() {
    if (matchdesk_strict_display::managed_host_clear()) {
      release_approved_image();
      return true;
    }
    const auto scope = matchdesk_display_owner::secure_console_directory();
    if (scope.empty()) {
      release_approved_image();
      return false;
    }
    return approved_service_running(scope);
  }
}  // namespace matchdesk_trial_host
#else
namespace matchdesk_trial_host {
  inline bool managed_host_allowed() {
    return false;
  }
}
#endif
