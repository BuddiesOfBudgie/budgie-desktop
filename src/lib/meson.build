# libbudgiempris: minimal static library containing only the shared MPRIS
# types (DBus interfaces, MprisClient, MprisTracker).

libbudgiempris = static_library(
    'budgie-mpris',
    'mpris.vala',
    dependencies: [
        dep_giounix,
        dep_gtk3,
    ],
    vala_header: 'budgie-mpris.h',
    vala_vapi: 'budgie-mpris.vapi',
    install: false,
)

link_libbudgiempris = declare_dependency(
    link_with: libbudgiempris,
    include_directories: include_directories('.'),
)

# libbudgieprivate provides a private ABI for Raven + Panel

# Also compiled into budgie-launch, which talks to the launcher service without libbudgieprivate
launcher_dbus_sources = files('launcher/dbus.vala')
init_sources = files(
    'init/init.vala',
    'init/init-system.vala',
    'init/noop.vala',
    'init/systemd.vala',
)

libbudgieprivate_sources = [
    init_sources,
    launcher_dbus_sources,
    'animation.vala',
    'application.vala',
    'applicationactionlist.vala',
    'launcher/client.vala',
    'launcher/context.vala',
    'toplevel.vala',
    'shadow.vala',
    'manager.vala',
    'notification.vala',
    'switcheroo.vala',
]

libbudgieprivate = shared_library(
    'budgie-private',
    libbudgieprivate_sources,
    dependencies: [
        libpanelplugin_vapi,
        dep_peas,
        dep_giounix,
        dep_gtk3,
        meson.get_compiler('c').find_library('m', required: false),
        link_libpanelplugin,
    ],
    version: '0.0.0',
    install: true,
)

link_libbudgieprivate = declare_dependency(
    link_with: libbudgieprivate,
    dependencies: [
        link_libpanelplugin,
    ],
    include_directories: [
        include_directories('.'),
    ],
)

# Expose the current directory so that we can use vapidir
dir_libbudgieprivate = meson.current_source_dir()

# create static library for our libxfce4windowing wrapper
wayland_sources = files(
    'waylandclient.vala',
)

wayland_deps = [
    dep_giounix,
    dep_gtk3,
    dep_xfce4windowing,
    meson.get_compiler('c').find_library('m', required: false),
]

top_vapidir = join_paths(meson.project_source_root(), 'vapi')

# Build as a static library
libbudgiewayland = static_library(
    'budgie-waylandclient',
    wayland_sources,
    dependencies: wayland_deps,
    vala_header: 'budgie-waylandclient.h',
    vala_vapi: 'budgie-waylandclient.vapi',
    install: false,  # Don't install - internal use only
    vala_args: [
        '--vapidir', top_vapidir
    ],
)

# Create dependency object for linking
link_libbudgiewayland = declare_dependency(
    link_with: libbudgiewayland,
    include_directories: include_directories('.'),
)

budgie_pot_targets += [libbudgiempris, libbudgieprivate, libbudgiewayland]
