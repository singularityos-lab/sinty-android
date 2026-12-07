namespace Sinty.Windows {

    public class LaunchDialog : Singularity.Widgets.ConfirmDialog {
        public signal void retry ();

        public string package_name;

        private Gtk.Spinner spinner;
        private Gtk.Label status;
        private bool failed;

        public LaunchDialog (Gtk.Application app, string package_name, string label) {
            base (app, _("Opening %s").printf (label), null, null, _("Try Again"), ActionStyle.SUGGESTED);
            this.package_name = package_name;
            closes_on_primary = false;
            primary_sensitive = false;

            var progress = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            progress.halign = Gtk.Align.CENTER;
            spinner = new Gtk.Spinner ();
            spinner.spinning = true;
            progress.append (spinner);
            status = new Gtk.Label (_("Starting Android…"));
            status.wrap = true;
            status.max_width_chars = 40;
            status.justify = Gtk.Justification.CENTER;
            progress.append (status);
            custom_area.append (progress);

            response.connect ((answer) => {
                if (answer == Response.PRIMARY && failed) retry ();
            });
        }

        public void guest_starting () {
            failed = false;
            spinner.visible = true;
            status.remove_css_class ("error");
            status.label = _("Starting Android…");
            primary_sensitive = false;
        }

        public void guest_opening () {
            status.label = _("Opening the app…");
        }

        public void guest_failed (string message) {
            failed = true;
            spinner.visible = false;
            status.label = message;
            status.add_css_class ("error");
            primary_sensitive = true;
            focus_primary ();
        }
    }
}
