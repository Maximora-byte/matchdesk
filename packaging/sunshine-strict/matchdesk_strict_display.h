#pragma once

#include <cstddef>
#include <optional>
#include <string>
#include <string_view>

#ifdef _WIN32
#include <winsock2.h>
#include <windows.h>
#endif

namespace matchdesk_strict_display {
  constexpr bool required(std::string_view mode) {
    return mode != "disabled";
  }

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

  inline std::optional<active_output> read_single_virtual_output() {
    // A one-path buffer makes extra active targets, including clone targets, a failure.
    UINT32 paths = 1;
    DISPLAYCONFIG_PATH_INFO path {};
    DISPLAYCONFIG_MODE_INFO modes[4] {};
    UINT32 mode_count = 4;
    if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &paths, &path, &mode_count, modes, nullptr) != ERROR_SUCCESS ||
        paths != 1 || !(path.flags & DISPLAYCONFIG_PATH_ACTIVE) || !path.targetInfo.targetAvailable ||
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
  inline bool inspect(std::string_view, std::string_view = {}) {
    return false;
  }
#endif

  inline bool can_capture(std::string_view mode, std::string_view path, std::string_view source) {
    return !required(mode) || (mode == "required" && !source.empty() && inspect(path, source));
  }

  inline bool topology_ok(std::string_view mode, std::string_view path) {
    return !required(mode) || (mode == "required" && inspect(path));
  }
}  // namespace matchdesk_strict_display
