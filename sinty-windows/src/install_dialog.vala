namespace Sinty.Windows {

    public class InstallDialog : Singularity.Widgets.ConfirmDialog {
        private const int ICON_SIZE = 64;

        public signal void retry ();

        private Singularity.Remote.GuestLink? link;
        private FileInputStream package_stream;
        private Gtk.Box progress;
        private Gtk.Spinner spinner;
        private Gtk.Label status;
        private ulong waiting;
        private bool wanted;
        private bool failed;

        public InstallDialog (Gtk.Application app, PackageDetails details, FileInputStream package_stream) {
            base (app, _("Install %s?").printf (details.label), null,
                  _("It is added to your Android apps and opens in a window of its own."),
                  _("Install"), ActionStyle.SUGGESTED);
            this.package_stream = package_stream;
            closes_on_primary = false;

            var icon = picture_of (details.icon);
            if (icon == null) icon = new Gtk.Image.from_icon_name ("application-x-executable") { pixel_size = ICON_SIZE };
            custom_area.append (icon);
            var name = new Gtk.Label (details.version != ""
                ? _("Version %s").printf (details.version) + " · " + details.package_name
                : details.package_name);
            name.add_css_class ("dim-label");
            name.add_css_class ("caption");
            name.selectable = true;
            name.wrap = true;
            custom_area.append (name);

            var group = new Singularity.Widgets.PreferencesGroup (_("This App Can"));
            var allowed = details.described_permissions ();
            foreach (var permission in allowed) group.add_row (new Singularity.Widgets.ActionRow (permission, null));
            if (allowed.length == 0) group.add_row (new Singularity.Widgets.ActionRow (_("Run without special permissions"), null));
            var scroller = new Gtk.ScrolledWindow ();
            scroller.hscrollbar_policy = Gtk.PolicyType.NEVER;
            scroller.propagate_natural_height = true;
            scroller.max_content_height = 220;
            scroller.child = group;
            scroller.margin_top = 4;
            custom_area.append (scroller);

            progress = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            progress.halign = Gtk.Align.CENTER;
            progress.margin_top = 4;
            spinner = new Gtk.Spinner ();
            spinner.spinning = true;
            progress.append (spinner);
            status = new Gtk.Label (_("Starting Android…"));
            status.wrap = true;
            status.max_width_chars = 40;
            status.justify = Gtk.Justification.CENTER;
            progress.append (status);
            custom_area.append (progress);

            response.connect (on_response);
            focus_primary ();
        }

        public void guest_ready (Singularity.Remote.GuestLink link) {
            this.link = link;
            if (failed) return;
            if (wanted) {
                begin ();
                return;
            }
            progress.visible = false;
        }

        public void guest_failed (string message) {
            link = null;
            failed = true;
            wanted = false;
            spinner.visible = false;
            status.label = message;
            status.add_css_class ("error");
            progress.visible = true;
            primary_label = _("Try Again");
            primary_sensitive = true;
        }

        public void guest_starting () {
            failed = false;
            spinner.visible = true;
            status.remove_css_class ("error");
            status.label = wanted ? _("Starting Android. The app is installed as soon as it is ready.") : _("Starting Android…");
            progress.visible = true;
            primary_label = _("Install");
            primary_sensitive = !wanted;
        }

        private static Gtk.Widget? picture_of (Bytes data) {
            if (data.get_size () == 0) return null;
            try {
                var texture = Gdk.Texture.from_bytes (data);
                var image = new Gtk.Image.from_paintable (texture);
                image.pixel_size = ICON_SIZE;
                return image;
            } catch (Error e) {
                return null;
            }
        }

        private void on_response (Response answer) {
            if (answer != Response.PRIMARY) {
                close_package ();
                return;
            }
            if (failed) {
                wanted = true;
                retry ();
                return;
            }
            if (link == null || !link.ready) {
                wanted = true;
                guest_starting ();
                return;
            }
            begin ();
        }

        private void begin () {
            var descriptor = package_stream as FileDescriptorBased;
            if (descriptor == null) {
                fail (_("The package cannot be read."));
                return;
            }
            waiting = link.installed.connect (on_installed);
            try {
                link.install (descriptor.get_fd ());
            } catch (Error e) {
                link.disconnect (waiting);
                fail (e.message);
                return;
            }
            primary_sensitive = false;
            has_cancel = false;
            closable = false;
            spinner.visible = true;
            status.remove_css_class ("error");
            status.label = _("Installing…");
            progress.visible = true;
        }

        private void on_installed (bool done, string message) {
            link.disconnect (waiting);
            close_package ();
            var app = application;
            destroy ();
            if (done) return;
            show_failure (app, message);
        }

        private void fail (string message) {
            close_package ();
            var app = application;
            destroy ();
            show_failure (app, message);
        }

        private void close_package () {
            try {
                package_stream.close ();
            } catch (Error e) {
            }
        }

        public static void show_failure (Gtk.Application? app, string message) {
            if (app == null) return;
            var notice = new Singularity.Widgets.ConfirmDialog.message (
                app, _("The app could not be installed"), null,
                message != "" ? message : _("Android did not say why."));
            notice.present ();
        }
    }
}
