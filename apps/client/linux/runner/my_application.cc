#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gio/gunixsocketaddress.h>
#include <glib/gstdio.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <unistd.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GSocketService* activations;
  FlMethodChannel* update_channel;
  gboolean ready_exit_armed;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

namespace {

constexpr gsize kMaxUpdateJsonBytes = 65536;
gboolean update_suppress_auto_exit = FALSE;

bool update_has_control_chars(const gchar* value) {
  if (value == nullptr) return true;
  for (const unsigned char* p = reinterpret_cast<const unsigned char*>(value); *p != 0; ++p) {
    if (*p < 0x20 || *p == 0x7f) return true;
  }
  return false;
}

bool update_is_https_url(const gchar* url) {
  if (url == nullptr || update_has_control_chars(url)) return false;
  size_t len = strlen(url);
  if (len < 9 || len > 16384) return false;
  for (size_t i = 0; i < len; ++i) {
    if (static_cast<unsigned char>(url[i]) <= 32) return false;
  }
  if (g_ascii_strncasecmp(url, "https://", 8) != 0) return false;
  const char* host = url + 8;
  const char* end = host + strcspn(host, "/?#");
  return end > host;
}

std::string update_self_exe_path() {
  size_t size = 1024;
  while (size <= 1024 * 1024) {
    std::vector<char> buf(size + 1, '\0');
    ssize_t n = readlink("/proc/self/exe", buf.data(), size);
    if (n > 0 && static_cast<size_t>(n) < size) {
      return std::string(buf.data(), static_cast<size_t>(n));
    }
    size *= 2;
  }
  return "";
}

gchar* update_read_bounded(const gchar* path, gsize* out_len) {
  int fd = open(path, O_RDONLY | O_CLOEXEC);
  if (fd < 0) return nullptr;
  struct stat st;
  if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0 ||
      static_cast<guint64>(st.st_size) > kMaxUpdateJsonBytes) {
    close(fd);
    return nullptr;
  }
  gsize expected = static_cast<gsize>(st.st_size);
  std::vector<char> data(expected);
  gsize offset = 0;
  while (offset < expected) {
    ssize_t n = read(fd, data.data() + offset, expected - offset);
    if (n <= 0) {
      close(fd);
      return nullptr;
    }
    offset += static_cast<gsize>(n);
  }
  close(fd);
  gchar* result = static_cast<gchar*>(g_malloc(offset + 1));
  memcpy(result, data.data(), offset);
  result[offset] = '\0';
  if (out_len != nullptr) *out_len = offset;
  return result;
}

std::string update_json_string_field(const gchar* json, const char* field) {
  std::string text(json != nullptr ? json : "");
  std::string needle = std::string("\"") + field + "\"";
  size_t pos = text.find(needle);
  if (pos == std::string::npos) return "";
  pos = text.find(':', pos + needle.size());
  if (pos == std::string::npos) return "";
  ++pos;
  while (pos < text.size() &&
         (text[pos] == ' ' || text[pos] == '\t' || text[pos] == '\r' || text[pos] == '\n')) {
    ++pos;
  }
  if (pos >= text.size() || text[pos] != '"') return "";
  ++pos;
  std::string out;
  while (pos < text.size()) {
    char c = text[pos++];
    if (c == '"') return out;
    if (c == '\\') {
      if (pos >= text.size()) return "";
      char esc = text[pos++];
      if (esc == '"' || esc == '\\' || esc == '/') {
        out.push_back(esc);
      } else {
        return "";
      }
    } else {
      if (static_cast<unsigned char>(c) < 0x20) return "";
      out.push_back(c);
    }
  }
  return "";
}

bool update_json_int_field(const gchar* json, const char* field, gint64* out) {
  std::string text(json != nullptr ? json : "");
  std::string needle = std::string("\"") + field + "\"";
  size_t pos = text.find(needle);
  if (pos == std::string::npos) return false;
  pos = text.find(':', pos + needle.size());
  if (pos == std::string::npos) return false;
  ++pos;
  while (pos < text.size() && g_ascii_isspace(text[pos])) ++pos;
  if (pos >= text.size() || !(g_ascii_isdigit(text[pos]) || text[pos] == '-')) return false;
  const char* start = text.c_str() + pos;
  char* end = nullptr;
  gint64 value = g_ascii_strtoll(start, &end, 10);
  if (end == start) return false;
  while (*end != '\0' && g_ascii_isspace(*end)) ++end;
  if (*end != ',' && *end != '}') return false;
  *out = value;
  return true;
}

FlValue* update_map_lookup_string(FlValue* args, const char* key) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) return nullptr;
  size_t length = fl_value_get_length(args);
  for (size_t i = 0; i < length; ++i) {
    FlValue* k = fl_value_get_map_key(args, i);
    if (k != nullptr && fl_value_get_type(k) == FL_VALUE_TYPE_STRING &&
        strcmp(fl_value_get_string(k), key) == 0) {
      FlValue* v = fl_value_get_map_value(args, i);
      if (v != nullptr && fl_value_get_type(v) == FL_VALUE_TYPE_STRING) return v;
      return nullptr;
    }
  }
  return nullptr;
}

bool update_canonical_under(const gchar* path, const gchar* root_canonical) {
  if (root_canonical == nullptr || *root_canonical == '\0') return false;
  size_t root_len = strlen(root_canonical);
  size_t path_len = strlen(path);
  return path_len > root_len &&
         strncmp(path, root_canonical, root_len) == 0 &&
         path[root_len] == '/';
}

bool update_validate_helper(const gchar* raw_helper, const gchar* exe_dir,
                            gchar** canonical_helper_out) {
  if (raw_helper == nullptr || update_has_control_chars(raw_helper) || exe_dir == nullptr) {
    return false;
  }
  g_autofree gchar* expected_raw = g_build_filename(exe_dir, "onagents-updater", nullptr);
  gchar* expected_real = realpath(expected_raw, nullptr);
  gchar* helper_real = realpath(raw_helper, nullptr);
  bool ok = expected_real != nullptr && helper_real != nullptr &&
            strcmp(expected_real, helper_real) == 0 &&
            access(helper_real, X_OK) == 0;
  g_free(expected_real);
  if (!ok) {
    g_free(helper_real);
    return false;
  }
  *canonical_helper_out = helper_real;
  return true;
}

bool update_validate_job(const gchar* raw_job, gchar** canonical_job_out) {
  if (raw_job == nullptr || !g_path_is_absolute(raw_job) ||
      update_has_control_chars(raw_job)) {
    return false;
  }
  struct stat st;
  if (stat(raw_job, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0 ||
      static_cast<guint64>(st.st_size) > kMaxUpdateJsonBytes) {
    return false;
  }
  gchar* job_real = realpath(raw_job, nullptr);
  if (job_real == nullptr) return false;
  bool ok = false;
  gchar* home_real = realpath(g_get_home_dir(), nullptr);
  if (home_real != nullptr) {
    ok = update_canonical_under(job_real, home_real);
    g_free(home_real);
  }
  if (!ok) {
    const gchar* xdg_data = g_get_user_data_dir();
    gchar* xdg_real = xdg_data != nullptr ? realpath(xdg_data, nullptr) : nullptr;
    if (xdg_real != nullptr) {
      ok = update_canonical_under(job_real, xdg_real);
      g_free(xdg_real);
    }
  }
  if (!ok) {
    g_free(job_real);
    return false;
  }
  *canonical_job_out = job_real;
  return true;
}

void update_respond(FlMethodCall* call, FlValue* value) {
  g_autoptr(GError) error = nullptr;
  fl_method_call_respond_success(call, value, &error);
}

void update_respond_error(FlMethodCall* call, const char* code, const char* message) {
  g_autoptr(GError) error = nullptr;
  fl_method_call_respond_error(call, code, message, nullptr, &error);
}

gboolean update_exit_timeout_cb(gpointer) {
  fflush(nullptr);
  exit(0);
  return G_SOURCE_REMOVE;
}

bool update_spawn_helper(const gchar* helper, const gchar* job) {
  gchar* argv[] = {const_cast<gchar*>(helper), const_cast<gchar*>("--job"),
                   const_cast<gchar*>(job), nullptr};
  g_autoptr(GError) error = nullptr;
  gboolean ok = g_spawn_async(nullptr, argv, nullptr, G_SPAWN_SEARCH_PATH, nullptr, nullptr,
                             nullptr, &error);
  return ok == TRUE;
}

void update_try_ready_install_on_exit() {
  if (update_suppress_auto_exit) return;
  update_suppress_auto_exit = TRUE;
  const gchar* xdg = g_getenv("XDG_DATA_HOME");
  g_autofree gchar* ready_path = (xdg != nullptr && g_str_has_prefix(xdg, "/"))
      ? g_build_filename(xdg, "onagents", "updates", "ready-install.json", nullptr)
      : g_build_filename(g_get_home_dir(), ".local", "share", "onagents", "updates",
                         "ready-install.json", nullptr);
  g_autofree gchar* content = update_read_bounded(ready_path, nullptr);
  if (content == nullptr) return;
  std::string job_field = update_json_string_field(content, "jobPath");
  if (job_field.empty()) return;
  std::string helper_field = update_json_string_field(content, "helperPath");

  std::string exe_path = update_self_exe_path();
  if (exe_path.empty()) return;
  g_autofree gchar* exe_dir = g_path_get_dirname(exe_path.c_str());
  g_autofree gchar* expected_helper =
      g_build_filename(exe_dir, "onagents-updater", nullptr);
  if (!helper_field.empty() &&
      strcmp(helper_field.c_str(), expected_helper) != 0) {
    return;
  }
  g_autofree gchar* helper = nullptr;
  g_autofree gchar* job = nullptr;
  if (!update_validate_helper(expected_helper, exe_dir, &helper) ||
      !update_validate_job(job_field.c_str(), &job)) {
    return;
  }
  update_spawn_helper(helper, job);
}

void update_method_call_cb(FlMethodChannel*, FlMethodCall* call, gpointer) {
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);

  if (strcmp(method, "info") == 0) {
    std::string exe_path = update_self_exe_path();
    g_autofree gchar* exe_dir =
        exe_path.empty() ? g_strdup("") : g_path_get_dirname(exe_path.c_str());

    const char* kind = "linuxTar";
    const gchar* flatpak = g_getenv("FLATPAK_ID");
    if (flatpak != nullptr && *flatpak != '\0') {
      kind = "linuxFlatpak";
    } else if (g_str_has_prefix(exe_path.c_str(), "/usr/lib/onagents/")) {
      kind = "linuxRpm";
      g_autofree gchar* format_path =
          g_build_filename(exe_dir, "install-format", nullptr);
      gchar* format_content = nullptr;
      if (g_file_get_contents(format_path, &format_content, nullptr, nullptr) &&
          format_content != nullptr) {
        g_strstrip(format_content);
        if (strcmp(format_content, "deb") == 0) kind = "linuxDeb";
        if (strcmp(format_content, "rpm") == 0) kind = "linuxRpm";
      }
      if (strcmp(kind, "linuxRpm") == 0 &&
          g_file_test("/var/lib/dpkg/info/onagents.list", G_FILE_TEST_EXISTS) &&
          !(format_content != nullptr && strcmp(format_content, "rpm") == 0)) {
        kind = "linuxDeb";
      }
    }

    std::string version = "0.0.0";
#ifdef ONAGENTS_VERSION_NAME
    version = ONAGENTS_VERSION_NAME;
#endif
    gint64 build = 0;
    g_autofree gchar* release_path =
        g_build_filename(exe_dir, "data", "release.json", nullptr);
    gsize release_len = 0;
    g_autofree gchar* release_json = update_read_bounded(release_path, &release_len);
    if (release_json != nullptr) {
      std::string parsed_version = update_json_string_field(release_json, "version");
      gint64 parsed_build = 0;
      if (!parsed_version.empty() && parsed_version.size() <= 64) {
        version = parsed_version;
      }
      if (update_json_int_field(release_json, "build", &parsed_build) &&
          parsed_build > 0) {
        build = parsed_build;
      }
    }

    g_autoptr(FlValue) info = fl_value_new_map();
    fl_value_set_string_take(info, "version", fl_value_new_string(version.c_str()));
    fl_value_set_string_take(info, "build", fl_value_new_int(build));
    fl_value_set_string_take(info, "installKind", fl_value_new_string(kind));
    fl_value_set_string_take(info, "supportedAbis", fl_value_new_list());
    fl_value_set_string_take(info, "certificateSha256", fl_value_new_null());
    update_respond(call, info);
    return;
  }

  if (strcmp(method, "openExternalUrl") == 0) {
    const gchar* url = (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_STRING)
                           ? fl_value_get_string(args) : nullptr;
    if (!update_is_https_url(url)) {
      g_autoptr(FlValue) result = fl_value_new_bool(FALSE);
      update_respond(call, result);
      return;
    }
    gchar* argv[] = {const_cast<gchar*>("xdg-open"), const_cast<gchar*>(url), nullptr};
    g_autoptr(GError) error = nullptr;
    gboolean ok = g_spawn_async(nullptr, argv, nullptr, G_SPAWN_SEARCH_PATH, nullptr,
                               nullptr, nullptr, &error);
    g_autoptr(FlValue) result = fl_value_new_bool(ok == TRUE);
    update_respond(call, result);
    return;
  }

  if (strcmp(method, "openPath") == 0) {
    const gchar* path = (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_STRING)
                            ? fl_value_get_string(args) : nullptr;
    if (path == nullptr || *path == '\0' || update_has_control_chars(path) ||
        !g_file_test(path, G_FILE_TEST_EXISTS)) {
      g_autoptr(FlValue) result = fl_value_new_bool(FALSE);
      update_respond(call, result);
      return;
    }
    g_autofree gchar* dir = g_path_get_dirname(path);
    gchar* argv[] = {const_cast<gchar*>("xdg-open"), dir, nullptr};
    g_autoptr(GError) error = nullptr;
    gboolean ok = g_spawn_async(nullptr, argv, nullptr, G_SPAWN_SEARCH_PATH, nullptr,
                               nullptr, nullptr, &error);
    g_autoptr(FlValue) result = fl_value_new_bool(ok == TRUE);
    update_respond(call, result);
    return;
  }

  if (strcmp(method, "launchHelperAndExit") == 0) {
    FlValue* helper_value = update_map_lookup_string(args, "helperPath");
    FlValue* job_value = update_map_lookup_string(args, "jobPath");
    const gchar* raw_helper =
        helper_value != nullptr ? fl_value_get_string(helper_value) : nullptr;
    const gchar* raw_job =
        job_value != nullptr ? fl_value_get_string(job_value) : nullptr;
    std::string exe_path = update_self_exe_path();
    g_autofree gchar* exe_dir =
        exe_path.empty() ? nullptr : g_path_get_dirname(exe_path.c_str());
    g_autofree gchar* helper = nullptr;
    g_autofree gchar* job = nullptr;
    if (exe_dir == nullptr ||
        !update_validate_helper(raw_helper, exe_dir, &helper) ||
        !update_validate_job(raw_job, &job)) {
      update_respond_error(call, "invalid", "invalid helper or job path");
      return;
    }
    if (!update_spawn_helper(helper, job)) {
      update_respond_error(call, "spawn", "failed to start updater helper");
      return;
    }
    update_suppress_auto_exit = TRUE;
    g_autoptr(FlValue) result = fl_value_new_null();
    update_respond(call, result);
    g_timeout_add(200, update_exit_timeout_cb, nullptr);
    return;
  }

  g_autoptr(GError) error = nullptr;
  fl_method_call_respond_not_implemented(call, &error);
}

}  // namespace

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  // GtkApplication also routes later launch requests here over D-Bus.
  GList* windows = gtk_application_get_windows(GTK_APPLICATION(application));
  if (windows != nullptr) {
    GtkWindow* existing = GTK_WINDOW(windows->data);
    gtk_window_deiconify(existing);
    gtk_window_present(existing);
    return;
  }
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "OnAgents");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "OnAgents");
  }

  gtk_window_set_default_size(window, 1320, 860);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  g_autofree gchar* icon_path = g_build_filename(
      fl_dart_project_get_assets_path(project), "..", "onagents.png", nullptr);
  gtk_window_set_icon_from_file(window, icon_path, nullptr);
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  // Flutter's Linux exit handler detaches the window before GTK shutdown.
  // Stop the engine while its view still holds a valid graphics context.
  // This joins the raster thread before process exit tears down Mesa/LLVM.
  g_signal_connect_object(application, "shutdown", G_CALLBACK(g_object_run_dispose),
                          fl_view_get_engine(view), G_CONNECT_SWAPPED);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #ffffff00
  // for transparent.
  gdk_rgba_parse(&background_color, "#ffffff");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(fl_view_get_engine(view));
  FlStandardMethodCodec* codec = fl_standard_method_codec_new();
  self->update_channel = fl_method_channel_new(
      messenger, "dev.looopmax.onagents/update.v1", FL_METHOD_CODEC(codec));
  g_object_unref(codec);
  fl_method_channel_set_method_call_handler(self->update_channel, update_method_call_cb,
                                            nullptr, nullptr);
  self->ready_exit_armed = TRUE;

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

static gboolean on_activation(GSocketService*, GSocketConnection* connection,
                              GObject*, gpointer data) {
  // A connection can only request that we present the existing window.
  // Never forward command-line arguments or paths between processes.
  GSocket* socket = g_socket_connection_get_socket(connection);
  g_autoptr(GCredentials) peer = g_socket_get_credentials(socket, nullptr);
  if (peer != nullptr && g_credentials_get_unix_user(peer, nullptr) == geteuid()) {
    g_application_activate(G_APPLICATION(data));
  }
  return TRUE;
}

// A desktop launched without a session bus (or from a different session
// bus) still needs a single atomic owner. Linux drops the abstract address
// when the process exits, including after a crash.
static gboolean become_primary(MyApplication* self, GError** error) {
  g_autofree gchar* name = g_strdup_printf("%s.client.%u", APPLICATION_ID,
                                           static_cast<guint>(geteuid()));
  g_autoptr(GSocketAddress) address = g_unix_socket_address_new_with_type(
      name, -1, G_UNIX_SOCKET_ADDRESS_ABSTRACT);
  self->activations = g_socket_service_new();
  g_signal_connect(self->activations, "incoming", G_CALLBACK(on_activation),
                   self);
  for (int attempt = 0; attempt < 10; ++attempt) {
    g_autoptr(GError) bind_error = nullptr;
    if (g_socket_listener_add_address(
            G_SOCKET_LISTENER(self->activations), address,
            G_SOCKET_TYPE_STREAM, G_SOCKET_PROTOCOL_DEFAULT, nullptr,
            nullptr, &bind_error)) {
      return TRUE;
    }
    if (!g_error_matches(bind_error, G_IO_ERROR, G_IO_ERROR_ADDRESS_IN_USE)) {
      g_propagate_error(error, g_steal_pointer(&bind_error));
      return FALSE;
    }
    g_autoptr(GSocketClient) client = g_socket_client_new();
    g_socket_client_set_enable_proxy(client, FALSE);
    g_socket_client_set_timeout(client, 1);
    g_autoptr(GSocketConnection) connection = g_socket_client_connect(
        client, G_SOCKET_CONNECTABLE(address), nullptr, nullptr);
    if (connection != nullptr) {
      return FALSE;
    }
    // Another launcher may be between bind() and listen(), or shutting down.
    g_usleep(20000);
  }
  g_set_error_literal(error, G_IO_ERROR, G_IO_ERROR_FAILED,
                      "Unable to contact the existing OnAgents window");
  return FALSE;
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  if (!g_application_get_is_remote(application) &&
      !become_primary(self, &error)) {
    if (error != nullptr) {
      g_warning("Failed to activate OnAgents: %s", error->message);
    }
    *exit_status = error == nullptr ? 0 : 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  if (MY_APPLICATION(application)->ready_exit_armed) {
    update_try_ready_install_on_exit();
  }
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  if (self->activations != nullptr) {
    g_socket_service_stop(self->activations);
    g_socket_listener_close(G_SOCKET_LISTENER(self->activations));
    g_clear_object(&self->activations);
  }
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  if (self->update_channel != nullptr) {
    fl_method_channel_set_method_call_handler(self->update_channel, nullptr, nullptr, nullptr);
    g_clear_object(&self->update_channel);
  }
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     static_cast<GApplicationFlags>(0), nullptr));
}
