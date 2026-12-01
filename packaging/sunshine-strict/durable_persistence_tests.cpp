#include "display_device/file_settings_persistence.h"

#include <windows.h>

#include <array>
#include <cassert>

int main() {
  const auto directory = std::filesystem::temp_directory_path();
  std::array<wchar_t, MAX_PATH> path {};
  assert(GetTempFileNameW(directory.c_str(), L"mdr", 0, path.data()));

  const std::vector<std::uint8_t> original {'o', 'l', 'd', 0};
  const std::vector<std::uint8_t> updated {'n', 'e', 'w', 0, 1};
  display_device::FileSettingsPersistence persistence(path.data(), true);
  assert(persistence.store(original));
  assert(persistence.load() == original);

  // Keeping the old state open without delete sharing prevents atomic replacement.
  const auto reader = CreateFileW(path.data(), GENERIC_READ, FILE_SHARE_READ,
                                  nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  assert(reader != INVALID_HANDLE_VALUE);
  assert(!persistence.store(updated));
  assert(CloseHandle(reader));
  assert(persistence.load() == original);
  assert(persistence.store(updated));
  assert(persistence.load() == updated);
  assert(persistence.clear());
}
