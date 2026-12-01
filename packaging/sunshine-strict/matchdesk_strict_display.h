#pragma once

#include <cstddef>
#include <optional>
#include <mutex>
#include <vector>
#include <string>
#include <string_view>

#ifdef _WIN32
#include <winsock2.h>
#include <windows.h>
#include <tlhelp32.h>
#endif

namespace matchdesk_strict_display {
  constexpr bool required(std::string_view mode) {
    return mode != "disabled";
  }

  constexpr bool managed(std::string_view mode) {
    return mode == "managed";
  }

  // Serializes managed display ownership across the HTTPS and RTSP handshakes.
  inline std::mutex launch_mutex;

  constexpr bool valid_output_id(std::string_view id) {
    if (id.size() != 38 || id.front() != '{' || id.back() != '}') {
      return false;
    }
    bool nonzero = false;
    for (std::size_t i = 1; i < id.size() - 1; ++i) {
      const char c = id[i];
      if (i == 9 || i == 14 || i == 19 || i == 24) {
        if (c != '-') {
          return false;
        }
      } else {
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) {
          return false;
        }
        nonzero = nonzero || c != '0';
      }
    }
    return nonzero;
  }

  constexpr bool valid_monitor_path(std::string_view path) {
    if (!(path.starts_with(R"(\\?\DISPLAY#)") || path.starts_with(R"(\\?\display#)")) || path.size() >= 128) {
      return false;
    }
    for (const unsigned char c : path) {
      if (c < 0x21 || c > 0x7e) {
        return false;
      }
    }
    return true;
  }

  constexpr int hex_digit(char c) {
    if (c >= '0' && c <= '9') {
      return c - '0';
    }
    if (c >= 'a' && c <= 'f') {
      return c - 'a' + 10;
    }
    if (c >= 'A' && c <= 'F') {
      return c - 'A' + 10;
    }
    return -1;
  }

  inline std::string decode_monitor_path(std::string_view encoded) {
    // Sunshine treats '#' in a raw monitor interface path as an inline comment.
    if (encoded.size() >= 256 || encoded.size() % 2 != 0) {
      return {};
    }
    std::string path;
    path.reserve(encoded.size() / 2);
    for (std::size_t i = 0; i < encoded.size(); i += 2) {
      const int high = hex_digit(encoded[i]);
      const int low = hex_digit(encoded[i + 1]);
      if (high < 0 || low < 0) {
        return {};
      }
      path.push_back(static_cast<char>(high * 16 + low));
    }
    return valid_monitor_path(path) ? path : std::string {};
  }

  constexpr bool valid_profile(std::string_view mode, bool normal_display_config_disabled,
                               std::string_view capture, std::string_view output_id, std::string_view path) {
    return mode == "required" && normal_display_config_disabled && capture == "ddx" &&
           valid_output_id(output_id) && valid_monitor_path(path);
  }

  constexpr bool valid_managed_profile(std::string_view mode, bool ensure_only_display, bool revert_on_disconnect,
                                        std::string_view capture, std::string_view output_id, std::string_view path) {
    return managed(mode) && ensure_only_display && revert_on_disconnect && capture == "ddx" &&
           valid_output_id(output_id) && valid_monitor_path(path);
  }

  enum class host_observation { absent, present, unknown };

  constexpr bool coexisting_host_permitted(host_observation service, host_observation process) {
    return service == host_observation::absent && process == host_observation::absent;
  }

  struct observation {
    bool query_ok;
    unsigned active_paths;
    bool active_target;
    bool indirect_virtual;
    bool expected_path;
    bool expected_source;
  };

  constexpr bool exclusive_output(const observation &state) {
    return state.query_ok && state.active_paths == 1 && state.active_target &&
           state.indirect_virtual && state.expected_path && state.expected_source;
  }

#ifdef _WIN32
  inline host_observation registered_desk_host() {
    const auto manager = OpenSCManagerW(nullptr, nullptr, SC_MANAGER_CONNECT);
    if (!manager) {
      return host_observation::unknown;
    }
    auto state = host_observation::absent;
    for (const auto *name : {L"RustDesk", L"MatchDesk"}) {
      const auto service = OpenServiceW(manager, name, SERVICE_QUERY_STATUS);
      if (service) {
        // A stopped service can start while the preview owns the display layout.
        CloseServiceHandle(service);
        state = host_observation::present;
        break;
      }
      if (GetLastError() != ERROR_SERVICE_DOES_NOT_EXIST) {
        state = host_observation::unknown;
        break;
      }
    }
    CloseServiceHandle(manager);
    return state;
  }

  inline host_observation running_desk_process() {
    const auto snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snapshot == INVALID_HANDLE_VALUE) {
      return host_observation::unknown;
    }
    PROCESSENTRY32W process {};
    process.dwSize = sizeof(process);
    auto state = host_observation::unknown;
    if (Process32FirstW(snapshot, &process)) {
      do {
        if (lstrcmpiW(process.szExeFile, L"RustDesk.exe") == 0 ||
            lstrcmpiW(process.szExeFile, L"MatchDesk.exe") == 0) {
          state = host_observation::present;
          break;
        }
      } while (Process32NextW(snapshot, &process));
      if (state != host_observation::present && GetLastError() == ERROR_NO_MORE_FILES) {
        state = host_observation::absent;
      }
    }
    CloseHandle(snapshot);
    return state;
  }

  inline bool managed_host_clear() {
    const auto service = registered_desk_host();
    return coexisting_host_permitted(service,
                                    service == host_observation::absent ? running_desk_process() : host_observation::unknown);
  }

  inline bool matches(std::wstring_view actual, std::string_view expected) {
    const std::wstring wide(expected.begin(), expected.end());
    return !actual.empty() && !wide.empty() &&
           CompareStringOrdinal(actual.data(), static_cast<int>(actual.size()),
                                wide.data(), static_cast<int>(wide.size()), TRUE) == CSTR_EQUAL;
  }

  struct active_output {
    DISPLAYCONFIG_TARGET_DEVICE_NAME target {};
    DISPLAYCONFIG_SOURCE_DEVICE_NAME source {};
  };

  inline std::optional<active_output> read_virtual_output(const DISPLAYCONFIG_PATH_INFO &path) {
    if (!(path.flags & DISPLAYCONFIG_PATH_ACTIVE) || !path.targetInfo.targetAvailable ||
        path.targetInfo.outputTechnology != DISPLAYCONFIG_OUTPUT_TECHNOLOGY_INDIRECT_VIRTUAL) {
      return std::nullopt;
    }

    active_output output;
    auto &target = output.target;
    target.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME;
    target.header.size = sizeof(target);
    target.header.adapterId = path.targetInfo.adapterId;
    target.header.id = path.targetInfo.id;
    if (DisplayConfigGetDeviceInfo(&target.header) != ERROR_SUCCESS ||
        target.outputTechnology != DISPLAYCONFIG_OUTPUT_TECHNOLOGY_INDIRECT_VIRTUAL) {
      return std::nullopt;
    }

    auto &source = output.source;
    source.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
    source.header.size = sizeof(source);
    source.header.adapterId = path.sourceInfo.adapterId;
    source.header.id = path.sourceInfo.id;
    if (DisplayConfigGetDeviceInfo(&source.header) != ERROR_SUCCESS || source.viewGdiDeviceName[0] == L'\0') {
      return std::nullopt;
    }
    return output;
  }

  inline std::optional<active_output> read_single_virtual_output() {
    // A one-path buffer makes extra active targets, including clone targets, a failure.
    UINT32 paths = 1;
    DISPLAYCONFIG_PATH_INFO path {};
    DISPLAYCONFIG_MODE_INFO modes[4] {};
    UINT32 mode_count = 4;
    if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &paths, &path, &mode_count, modes, nullptr) != ERROR_SUCCESS || paths != 1) {
      return std::nullopt;
    }
    return read_virtual_output(path);
  }

  inline bool active_target_matches(std::string_view expected_path, std::string_view expected_source) {
    if (!valid_monitor_path(expected_path) || expected_source.empty()) {
      return false;
    }
    UINT32 path_count = 0;
    UINT32 mode_count = 0;
    if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &path_count, &mode_count) != ERROR_SUCCESS || !path_count || !mode_count) {
      return false;
    }
    std::vector<DISPLAYCONFIG_PATH_INFO> paths(path_count);
    std::vector<DISPLAYCONFIG_MODE_INFO> modes(mode_count);
    if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &path_count, paths.data(), &mode_count, modes.data(), nullptr) != ERROR_SUCCESS) {
      return false;
    }
    for (UINT32 i = 0; i < path_count; ++i) {
      const auto output = read_virtual_output(paths[i]);
      if (!output || !matches(output->target.monitorDevicePath, expected_path) ||
          !matches(output->source.viewGdiDeviceName, expected_source)) {
        continue;
      }
      // An approved virtual display must already be independent of any cloned target.
      const auto &source = paths[i].sourceInfo;
      for (UINT32 j = 0; j < path_count; ++j) {
        const auto &other = paths[j].sourceInfo;
        if (j != i && source.id == other.id && source.adapterId.HighPart == other.adapterId.HighPart &&
            source.adapterId.LowPart == other.adapterId.LowPart) {
          return false;
        }
      }
      return true;
    }
    return false;
  }

  inline bool inspect(std::string_view expected_path, std::string_view expected_source = {}) {
    if (!valid_monitor_path(expected_path)) {
      return false;
    }
    const auto output = read_single_virtual_output();
    return output &&
           exclusive_output({true, 1, true, true, matches(output->target.monitorDevicePath, expected_path),
                             expected_source.empty() || matches(output->source.viewGdiDeviceName, expected_source)});
  }
#else
  inline bool managed_host_clear() {
    return false;
  }

  inline bool active_target_matches(std::string_view, std::string_view) {
    return false;
  }

  inline bool inspect(std::string_view, std::string_view = {}) {
    return false;
  }
#endif

  inline bool can_capture(std::string_view mode, std::string_view path, std::string_view source) {
    return !required(mode) || ((mode == "required" || managed(mode)) && !source.empty() && inspect(path, source));
  }

  inline bool topology_ok(std::string_view mode, std::string_view path) {
    return !required(mode) || ((mode == "required" || managed(mode)) && inspect(path));
  }
}  // namespace matchdesk_strict_display
