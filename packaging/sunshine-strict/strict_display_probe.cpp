#include "matchdesk_strict_display.h"
#include "matchdesk_trial_host.h"

#include <iostream>

int main(int argc, char *argv[]) {
  if (argc == 2 && std::string_view(argv[1]) == "--check-paired-host") {
#ifdef _WIN32
    const auto scope = matchdesk_display_owner::secure_console_directory();
    if (scope.empty()) {
      std::cerr << "Paired host not proven: a secured LocalSystem scope on the physical console could not be verified.\n";
      return 1;
    }
    if (matchdesk_trial_host::approved_service_running(scope)) {
      std::cout << "Paired host permitted: the approved live service and console host were verified.\n";
      return 0;
    }
    std::cerr << "Paired host not proven: the approved image, service, or live console capability did not match.\n";
#else
    std::cerr << "Paired host verification requires Windows.\n";
#endif
    return 1;
  }
  if (argc == 2 && std::string_view(argv[1]) == "--check-managed-host") {
    if (matchdesk_strict_display::managed_host_clear()) {
      std::cout << "No known RustDesk or MatchDesk host was detected.\n";
      return 0;
    }
    std::cerr << "Managed privacy cannot rule out a competing RustDesk or MatchDesk host.\n";
    return 1;
  }
#ifdef _WIN32
  if (const auto output = matchdesk_strict_display::read_single_virtual_output()) {
    std::string path;
    for (const wchar_t c : std::wstring_view(output->target.monitorDevicePath)) {
      if (c < 0x21 || c > 0x7e) {
        std::cerr << "The monitor interface contains an unsupported character.\n";
        return 1;
      }
      path.push_back(static_cast<char>(c));
    }
    if (!matchdesk_strict_display::valid_monitor_path(path)) {
      std::cerr << "The monitor interface format could not be verified.\n";
      return 1;
    }
    std::wcout << L"Monitor interface: " << output->target.monitorDevicePath
               << L"\nGDI source: " << output->source.viewGdiDeviceName << L'\n';
    constexpr auto digits = L"0123456789abcdef";
    std::wcout << L"matchdesk_strict_monitor_path_hex = ";
    for (const unsigned char c : path) {
      std::wcout << digits[c >> 4] << digits[c & 0xf];
    }
    std::wcout << L'\n';
    return 0;
  }
  std::cerr << "No sole active indirect virtual display could be verified.\n";
#else
  std::cerr << "The strict display probe requires Windows.\n";
#endif
  return 1;
}
