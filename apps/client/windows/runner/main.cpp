#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {

constexpr wchar_t kInstanceMutexName[] = L"Local\\OnAgents.Client.Instance";
constexpr wchar_t kActivateEventName[] = L"Local\\OnAgents.Client.Activate";
constexpr wchar_t kWindowClassName[] = L"ONAGENTS_CLIENT_WIN32_WINDOW";

void ActivateMainWindow(HWND window) {
  if (window == nullptr) {
    return;
  }
  if (IsIconic(window)) {
    ShowWindow(window, SW_RESTORE);
  } else {
    ShowWindow(window, SW_SHOW);
  }
  BringWindowToTop(window);
  SetForegroundWindow(window);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  // Create/open the activation event before claiming the mutex. This ordering
  // makes the event available even if two processes race during first launch.
  HANDLE activate_event = CreateEventW(nullptr, FALSE, FALSE, kActivateEventName);
  if (activate_event == nullptr) {
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  HANDLE instance_mutex = CreateMutexW(nullptr, TRUE, kInstanceMutexName);
  if (instance_mutex == nullptr) {
    CloseHandle(activate_event);
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  if (GetLastError() == ERROR_ALREADY_EXISTS) {
    // If this launch has foreground rights, pass them to the primary.
    HWND primary = FindWindowW(kWindowClassName, nullptr);
    // On simultaneous cold launches the primary may still be creating its
    // HWND. Give it a short head start without delaying normal repeat opens.
    for (int retry = 0; primary == nullptr && retry < 20; ++retry) {
      Sleep(20);
      primary = FindWindowW(kWindowClassName, nullptr);
    }
    DWORD pid = 0;
    if (primary != nullptr && GetWindowThreadProcessId(primary, &pid) != 0) {
      AllowSetForegroundWindow(pid);
    }
    SetEvent(activate_event);
    CloseHandle(instance_mutex);
    CloseHandle(activate_event);
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1320, 860);
  if (!window.Create(L"OnAgents", origin, size)) {
    ReleaseMutex(instance_mutex);
    CloseHandle(instance_mutex);
    CloseHandle(activate_event);
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  bool running = true;
  while (running) {
    DWORD result = MsgWaitForMultipleObjectsEx(1, &activate_event, INFINITE,
                                               QS_ALLINPUT, MWMO_INPUTAVAILABLE);
    if (result == WAIT_OBJECT_0) {
      ActivateMainWindow(window.GetHandle());
      continue;
    }
    if (result != WAIT_OBJECT_0 + 1) {
      break;
    }
    MSG msg;
    while (PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE)) {
      if (msg.message == WM_QUIT) {
        running = false;
        break;
      }
      TranslateMessage(&msg);
      DispatchMessage(&msg);
    }
  }

  ReleaseMutex(instance_mutex);
  CloseHandle(instance_mutex);
  CloseHandle(activate_event);
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
