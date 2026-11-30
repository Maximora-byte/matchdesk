#include "matchdesk_strict_display.h"

#include <iostream>

int main() {
#ifdef _WIN32
  if (const auto output = matchdesk_strict_display::read_single_virtual_output()) {
    std::wcout << L"Monitor interface: " << output->target.monitorDevicePath
               << L"\nGDI source: " << output->source.viewGdiDeviceName << L'\n';
    return 0;
  }
  std::cerr << "No sole active indirect virtual display could be verified.\n";
#else
  std::cerr << "The strict display probe requires Windows.\n";
#endif
  return 1;
}
