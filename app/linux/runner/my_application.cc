#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <fontconfig/fontconfig.h>

#include <initializer_list>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  GtkWindow* window;
  int width;
  int height;
  char* data;
  char* initial;
  bool ready;
  FlMethodChannel* host;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static char* books_folder() {
  const char* home = g_get_home_dir();
  for (const char* name : {"Books", "Knihy"}) {
    char* path = g_build_filename(home, name, nullptr);
    if (g_file_test(path, G_FILE_TEST_IS_DIR)) return path;
    g_free(path);
  }
  const char* docs = g_get_user_special_dir(G_USER_DIRECTORY_DOCUMENTS);
  return g_strdup(docs && g_file_test(docs, G_FILE_TEST_IS_DIR) ? docs : home);
}

static FlValue* font_families() {
  FlValue* names = fl_value_new_list();
  auto* filter = FcPatternCreate();
  auto* fields = FcObjectSetBuild(FC_FAMILY, FC_CHARSET, nullptr);
  auto* fonts = FcFontList(nullptr, filter, fields);
  auto* required = FcCharSetCreate();
  for (const char* p = "áčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ"; *p;
       p = g_utf8_next_char(p)) {
    FcCharSetAddChar(required, g_utf8_get_char(p));
  }
  for (int i = 0; i < fonts->nfont; ++i) {
    auto* font = fonts->fonts[i];
    FcChar8* name;
    FcCharSet* charset;
    if (FcPatternGetCharSet(font, FC_CHARSET, 0, &charset) == FcResultMatch &&
        FcCharSetIsSubset(required, charset) &&
        FcPatternGetString(font, FC_FAMILY, 0, &name) == FcResultMatch) {
      fl_value_append_take(names,
                           fl_value_new_string(reinterpret_cast<char*>(name)));
    }
  }
  FcCharSetDestroy(required);
  FcFontSetDestroy(fonts);
  FcObjectSetDestroy(fields);
  FcPatternDestroy(filter);
  return names;
}

static void handle_call(FlMethodChannel*, FlMethodCall* call,
                        gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  const char* name = fl_method_call_get_name(call);
  GtkWindow* window = self->window;
  g_autoptr(FlValue) result = nullptr;
  if (g_str_equal(name, "folders")) {
    g_autofree char* books = books_folder();
    result = fl_value_new_map();
    fl_value_set_string_take(result, "books", fl_value_new_string(books));
    fl_value_set_string_take(result, "data", fl_value_new_string(self->data));
  } else if (g_str_equal(name, "easyDictInstalled")) {
    g_autofree char* dict = g_find_program_in_path("easydict");
    g_autofree char* api = g_find_program_in_path("easydict-api");
    result = fl_value_new_bool(dict || api);
  } else if (g_str_equal(name, "hasFileAccess")) {
    result = fl_value_new_bool(TRUE);
  } else if (g_str_equal(name, "requestFileAccess")) {
    result = fl_value_new_null();
  } else if (g_str_equal(name, "initialBook")) {
    self->ready = true;
    if (self->initial) result = fl_value_new_string(self->initial);
    g_clear_pointer(&self->initial, g_free);
  } else if (g_str_equal(name, "fontFiles")) {
    result = fl_value_new_list();
  } else if (g_str_equal(name, "fontFamilies")) {
    result = font_families();
  } else if (g_str_equal(name, "toggleFullScreen")) {
    auto* surface = gtk_widget_get_window(GTK_WIDGET(window));
    if (gdk_window_get_state(surface) & GDK_WINDOW_STATE_FULLSCREEN)
      gtk_window_unfullscreen(window);
    else
      gtk_window_fullscreen(window);
  } else if (g_str_equal(name, "minimizeWindow")) {
    gtk_window_iconify(window);
  } else if (g_str_equal(name, "maximizeWindow")) {
    if (gtk_window_is_maximized(window))
      gtk_window_unmaximize(window);
    else
      gtk_window_maximize(window);
  } else if (g_str_equal(name, "moveWindow")) {
    auto* seat = gdk_display_get_default_seat(
        gtk_widget_get_display(GTK_WIDGET(window)));
    int x, y;
    gdk_device_get_position(gdk_seat_get_pointer(seat), nullptr, &x, &y);
    gtk_window_begin_move_drag(window, 1, x, y, GDK_CURRENT_TIME);
  } else if (g_str_equal(name, "closeWindow")) {
    gtk_window_close(window);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, result, nullptr);
}

static gboolean remember_size(GtkWidget* widget, GdkEventConfigure* event,
                              gpointer data) {
  auto* self = MY_APPLICATION(data);
  const auto state = gdk_window_get_state(gtk_widget_get_window(widget));
  if (!(state & (GDK_WINDOW_STATE_MAXIMIZED | GDK_WINDOW_STATE_FULLSCREEN))) {
    self->width = event->width;
    self->height = event->height;
  }
  return FALSE;
}

static gboolean save_size(GtkWidget* widget, GdkEvent*, gpointer data) {
  auto* self = MY_APPLICATION(data);
  const auto state = gdk_window_get_state(gtk_widget_get_window(widget));
  if (!(state & (GDK_WINDOW_STATE_MAXIMIZED | GDK_WINDOW_STATE_FULLSCREEN))) {
    gtk_window_get_size(GTK_WINDOW(widget), &self->width, &self->height);
  }
  g_autofree char* path = g_build_filename(self->data, "window", nullptr);
  g_autofree char* size = g_strdup_printf("%d %d", self->width, self->height);
  g_file_set_contents(path, size, -1, nullptr);
  return FALSE;
}

static gboolean resize_edge(GtkWidget* widget, GdkEventButton* event,
                            gpointer data) {
  if (event->button != 1) return FALSE;
  const int column = event->x < 5 ? 0
                     : event->x >= gtk_widget_get_allocated_width(widget) - 5
                         ? 2
                         : 1;
  const int row = event->y < 5                                              ? 0
                  : event->y >= gtk_widget_get_allocated_height(widget) - 5 ? 2
                                                                            : 1;
  const int edge = row * 3 + column;
  if (edge == 4) return FALSE;
  gtk_window_begin_resize_drag(
      GTK_WINDOW(data), static_cast<GdkWindowEdge>(edge > 4 ? edge - 1 : edge),
      1, event->x_root, event->y_root, event->time);
  return TRUE;
}

static void first_frame(FlView* view, gpointer) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

static void activate(GApplication* app) {
  auto* self = MY_APPLICATION(app);
  if (self->window) {
    gtk_window_present(self->window);
    return;
  }
  auto* window = GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(app)));
  self->window = window;
  self->data = g_build_filename(g_get_user_data_dir(), APPLICATION_ID, nullptr);
  g_mkdir_with_parents(self->data, 0700);
  g_autofree char* path = g_build_filename(self->data, "window", nullptr);
  g_autofree char* size = nullptr;
  if (!g_file_get_contents(path, &size, nullptr, nullptr) ||
      sscanf(size, "%d %d", &self->width, &self->height) != 2) {
    self->width = 674;
    self->height = 896;
  }
  gtk_window_set_title(window, "EasyReader");
  gtk_window_set_icon_name(window, APPLICATION_ID);
  gtk_window_set_decorated(window, FALSE);
  gtk_widget_set_size_request(GTK_WIDGET(window), 360, 360);
  gtk_window_set_default_size(window, self->width, self->height);
  g_signal_connect(window, "configure-event", G_CALLBACK(remember_size), self);
  g_signal_connect(window, "delete-event", G_CALLBACK(save_size), self);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  auto* view = fl_view_new(project);
  GdkRGBA white = {1, 1, 1, 1};
  fl_view_set_background_color(view, &white);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));
  g_signal_connect(view, "first-frame", G_CALLBACK(first_frame), nullptr);
  g_signal_connect(view, "button-press-event", G_CALLBACK(resize_edge), window);
  gtk_widget_realize(GTK_WIDGET(view));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  auto* messenger = fl_engine_get_binary_messenger(fl_view_get_engine(view));
  self->host = fl_method_channel_new(messenger, "easyreader/host",
                                     FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->host, handle_call, self,
                                            nullptr);
  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  gtk_widget_grab_focus(GTK_WIDGET(view));
}

static void open_file(GApplication* app, GFile** files, gint count,
                      const gchar*) {
  auto* self = MY_APPLICATION(app);
  activate(app);
  if (!count) return;
  g_autofree char* path = g_file_get_path(files[0]);
  if (!path) return;
  if (self->ready) {
    g_autoptr(FlValue) value = fl_value_new_string(path);
    fl_method_channel_invoke_method(self->host, "openBook", value, nullptr,
                                    nullptr, nullptr);
  } else {
    g_free(self->initial);
    self->initial = g_steal_pointer(&path);
  }
}

static void dispose(GObject* object) {
  auto* self = MY_APPLICATION(object);
  g_clear_pointer(&self->initial, g_free);
  g_clear_pointer(&self->data, g_free);
  g_clear_object(&self->host);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = activate;
  G_APPLICATION_CLASS(klass)->open = open_file;
  G_OBJECT_CLASS(klass)->dispose = dispose;
}

static void my_application_init(MyApplication*) {}

MyApplication* my_application_new() {
  g_set_prgname(APPLICATION_ID);
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_HANDLES_OPEN, nullptr));
}
