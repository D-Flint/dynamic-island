// Test-only Wayland pointer. Stays connected for a complete drag sequence.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <wayland-client.h>
#include "pointer-protocol.h"

// Registry callbacks bind the virtual pointer manager and seat advertised by the compositor.
static struct zwlr_virtual_pointer_manager_v1 *manager;
static struct wl_seat *seat;
static void global(void *data, struct wl_registry *registry, uint32_t id,
                   const char *interface, uint32_t version) {
  if (!strcmp(interface, "zwlr_virtual_pointer_manager_v1"))
    manager = wl_registry_bind(registry, id, &zwlr_virtual_pointer_manager_v1_interface, 1);
  if (!strcmp(interface, "wl_seat"))
    seat = wl_registry_bind(registry, id, &wl_seat_interface, 1);
}
static void removed(void *data, struct wl_registry *registry, uint32_t id) {}
static const struct wl_registry_listener listener = {global, removed};
// Millisecond timestamp source for Wayland pointer motion and button events.
static uint32_t now(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}
// Connect to Wayland, create a virtual pointer, and replay stdin motion/button commands until EOF.
int main(int argc, char **argv) {
  struct wl_display *display = wl_display_connect(NULL);
  if (!display || argc != 3) return 1;
  struct wl_registry *registry = wl_display_get_registry(display);
  wl_registry_add_listener(registry, &listener, NULL);
  wl_display_roundtrip(display);
  if (!manager || !seat) return 2;
  struct zwlr_virtual_pointer_v1 *pointer = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(manager, seat);
  // Read line-delimited commands ("m x y" or "b state") and acknowledge each flushed frame.
  char line[100]; unsigned x, y, state;
  while (fgets(line, sizeof(line), stdin)) {
    if (sscanf(line, "m %u %u", &x, &y) == 2)
      zwlr_virtual_pointer_v1_motion_absolute(pointer, now(), x, y, atoi(argv[1]), atoi(argv[2]));
    else if (sscanf(line, "b %u", &state) == 1)
      zwlr_virtual_pointer_v1_button(pointer, now(), 272, state);
    zwlr_virtual_pointer_v1_frame(pointer);
    if (wl_display_roundtrip(display) < 0) return 3;
    puts("ok"); fflush(stdout);
  }
  zwlr_virtual_pointer_v1_destroy(pointer);
  wl_display_flush(display);
  wl_display_disconnect(display);
  return 0;
}
