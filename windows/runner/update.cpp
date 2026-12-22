// Run from a private staging directory inside the portable installation.
// Replace only packaged files, leaving unrelated files and the library alone.
#include <windows.h>
#include <filesystem>
#include <vector>
#include <stdexcept>
namespace fs = std::filesystem;

static void checkPath(const fs::path& path) {
  DWORD flags = GetFileAttributesW(path.c_str());
  if (flags != INVALID_FILE_ATTRIBUTES && (flags & FILE_ATTRIBUTE_REPARSE_POINT))
    throw std::runtime_error("Unexpected link");
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR args, int) {
  wchar_t module[32768];
  GetModuleFileNameW(nullptr, module, 32768);
  const auto stage = fs::path(module).parent_path();
  const auto root = stage.parent_path();
  const auto app = root / L"jugni.exe";
  const auto payload = stage / L"new";
  const auto backup = stage / L"previous";
  if (stage.filename().wstring().find(L".jugni-update-") != 0 ||
      !fs::is_regular_file(app) || !fs::is_regular_file(payload / L"jugni.exe")) return 1;
  HANDLE parent = OpenProcess(SYNCHRONIZE, FALSE, wcstoul(args, nullptr, 10));
  if (parent) {
    DWORD status = WaitForSingleObject(parent, 60000);
    CloseHandle(parent);
    if (status != WAIT_OBJECT_0) return 2;
  }
  std::vector<fs::path> files, changed;
  bool success = false;
  try {
    checkPath(payload);
    for (const auto& item : fs::recursive_directory_iterator(payload)) {
      checkPath(item.path());
      if (!item.is_regular_file()) continue;
      auto relative = item.path().lexically_relative(payload);
      auto cursor = root;
      for (const auto& part : relative) {
        cursor /= part;
        checkPath(cursor);
      }
      if (fs::exists(cursor) && !fs::is_regular_file(cursor))
        throw std::runtime_error("Conflicting directory");
      files.push_back(relative);
    }
    for (const auto& file : files) {
      const auto target = root / file;
      fs::create_directories(target.parent_path());
      if (fs::exists(target)) {
        fs::create_directories((backup / file).parent_path());
        fs::rename(target, backup / file);
      }
      changed.push_back(file);
      fs::rename(payload / file, target);
    }
    success = true;
  } catch (...) {
    std::error_code ec;
    for (auto it = changed.rbegin(); it != changed.rend(); ++it) {
      if (!fs::exists(payload / *it, ec)) fs::remove(root / *it, ec);
      if (fs::exists(backup / *it, ec)) fs::rename(backup / *it, root / *it, ec);
    }
    MessageBoxW(nullptr, L"Could not install Jugni. Close any other copies and retry. "
                L"Any unrestored files remain in the update folder.", L"Jugni", MB_ICONERROR);
  }
  if (success) {
    std::error_code ec;
    fs::remove_all(backup, ec);
    fs::remove_all(payload, ec);
  }
  STARTUPINFOW startup{sizeof(STARTUPINFOW)};
  PROCESS_INFORMATION proc{};
  if (!CreateProcessW(app.c_str(), nullptr, nullptr, nullptr, FALSE, 0, nullptr,
                      root.c_str(), &startup, &proc)) {
    MessageBoxW(nullptr, L"Please start Jugni again.", L"Jugni", MB_ICONERROR);
    return 3;
  }
  CloseHandle(proc.hThread);
  CloseHandle(proc.hProcess);
  return success ? 0 : 4;
}
