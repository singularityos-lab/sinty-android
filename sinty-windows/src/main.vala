namespace Sinty.Windows {

    public class App : Singularity.Application {
        private Singularity.Remote.GuestLink? link;
        private AppEntries entries = new AppEntries ();
        private Singularity.Privacy.DeviceAccess microphone;
        private bool recording;
        private Singularity.Remote.GuestMachine? machine;
        private bool starting;
        private bool stopping;
        private uint shown;
        private uint busy;
        private uint idle_source;
        private const uint IDLE_SECONDS = 300;
        private const uint GRACE_SECONDS = 60;
        private GenericArray<string> pending_launches = new GenericArray<string> ();
        private GenericArray<File> pending_installs = new GenericArray<File> ();

        public App () {
            base ("dev.sinty.virtualization.windows", ApplicationFlags.HANDLES_COMMAND_LINE);
        }

        protected override int command_line (ApplicationCommandLine line) {
            var args = line.get_arguments ();
            if (args.length == 2 && args[1] == "--start") {
                start_guest ();
                return 0;
            }
            if (args.length == 3 && args[1] == "--launch") return launch (line, args[2]);
            if (args.length == 3 && args[1] == "--install") {
                return install (line, line.create_file_for_arg (args[2]));
            }
            if (args.length != 2 || args[1].has_prefix ("-")) {
                line.printerr ("usage: sinty-windows SOCKET\n       sinty-windows --start\n" +
                               "       sinty-windows --launch PACKAGE\n       sinty-windows --install FILE\n");
                return 2;
            }
            if (link != null) {
                line.printerr ("sinty-windows already shows %s\n", link.path);
                return 1;
            }
            try {
                serve (args[1]);
            } catch (Error e) {
                line.printerr ("%s: %s\n", args[1], e.message);
                return 1;
            }
            return 0;
        }

        private int launch (ApplicationCommandLine line, string package_name) {
            if (!Singularity.Remote.GuestLink.valid_package (package_name)) {
                line.printerr ("sinty-windows: %s is not an app\n", package_name);
                return 2;
            }
            pending_launches.add (package_name);
            start_guest ();
            return 0;
        }

        private int install (ApplicationCommandLine line, File package_file) {
            if (package_file.get_path () == null) {
                line.printerr ("sinty-windows: %s is not a local file\n", package_file.get_uri ());
                return 2;
            }
            pending_installs.add (package_file);
            start_guest ();
            return 0;
        }

        private void start_guest () {
            if (link != null && link.connected) {
                run_pending ();
                return;
            }
            if (starting || stopping) return;
            if (machine == null) {
                machine = Singularity.Remote.GuestMachine.find ("android");
                if (machine != null) machine.stopped.connect (guest_stopped);
            }
            if (machine == null) {
                entries.clear ();
                drop_pending ();
                tell (_("Android is not installed"), _("Install Android from the Store to open Android apps."));
                return;
            }
            starting = true;
            hold ();
            machine.start.begin (null, (obj, res) => {
                try {
                    machine.start.end (res);
                    serve (machine.heads_path);
                    run_pending ();
                } catch (Error e) {
                    warning ("%s", e.message);
                    drop_pending ();
                    tell (_("Android could not start"), e.message);
                }
                starting = false;
                release ();
            });
        }

        private void run_pending () {
            foreach (var name in pending_launches) link.launch (name);
            foreach (var file in pending_installs) open_install (file);
            drop_pending ();
            consider_idle ();
        }

        private void guest_stopped (int status) {
            stopping = false;
            if (idle_source != 0) {
                Source.remove (idle_source);
                idle_source = 0;
            }
            if (pending_launches.length > 0 || pending_installs.length > 0) start_guest ();
        }

        private void consider_idle () {
            if (idle_source != 0) {
                Source.remove (idle_source);
                idle_source = 0;
            }
            if (link == null || machine == null || !machine.running || stopping) return;
            if (shown > 0 || busy > 0 || recording) return;
            idle_source = Timeout.add_seconds (IDLE_SECONDS, () => {
                idle_source = 0;
                if (link == null || shown > 0 || busy > 0 || recording) return Source.REMOVE;
                stopping = true;
                machine.shut_down (link, GRACE_SECONDS);
                return Source.REMOVE;
            });
        }

        private void drop_pending () {
            pending_launches = new GenericArray<string> ();
            pending_installs = new GenericArray<File> ();
        }

        private void tell (string title, string body) {
            var note = new Notification (title);
            note.set_body (body);
            send_notification (null, note);
        }

        private void open_install (File package_file) {
            var path = package_file.get_path ();
            Singularity.Remote.GuestApp? described;
            FileInputStream stream;
            try {
                described = describe (path);
                stream = package_file.read ();
            } catch (Error e) {
                tell (_("This file cannot be installed"), e.message);
                return;
            }
            if (described == null) {
                tell (_("This file cannot be installed"), _("%s is not an Android app.").printf (package_file.get_basename ()));
                return;
            }
            var dialog = new InstallDialog (this, link, described, stream);
            busy++;
            consider_idle ();
            ((Gtk.Widget) dialog).destroy.connect (() => {
                busy--;
                consider_idle ();
            });
            dialog.present ();
        }

        private static Singularity.Remote.GuestApp? describe (string path) throws Error {
            var inspector = new Subprocess.newv ({ "sinty-apk", "inspect", path },
                SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
            Bytes output;
            Bytes errors;
            inspector.communicate (null, null, out output, out errors);
            if (!inspector.get_successful ()) {
                var said = ((string) errors.get_data ()).make_valid ((ssize_t) errors.get_size ()).strip ();
                throw new IOError.INVALID_DATA (said != "" ? said : "cannot read the package");
            }
            return Singularity.Remote.GuestApp.parse (output.get_data ());
        }

        private async void ask_microphone () {
            bool? answer = yield microphone.kept ();
            if (answer == null) {
                answer = yield ask (_("Let Android apps use the microphone?"),
                    _("They hear it only while one of them records, and each app still asks Android for its own permission."));
                yield microphone.remember (answer);
            }
            if (link != null) link.allow_microphone (answer && recording);
        }

        private async bool ask (string title, string description) {
            var dialog = new Singularity.Widgets.ConfirmDialog (this, title, "audio-input-microphone", description,
                _("Allow"), Singularity.Widgets.ConfirmDialog.ActionStyle.SUGGESTED);
            dialog.cancel_label = _("Don't Allow");
            bool allowed = false;
            dialog.response.connect ((response) => {
                allowed = response == Singularity.Widgets.ConfirmDialog.Response.PRIMARY;
                ask.callback ();
            });
            dialog.present ();
            yield;
            return allowed;
        }

        private void serve (string path) throws Error {
            link = new Singularity.Remote.GuestLink (path);
            link.head_opened.connect ((session) => {
                var window = new HeadWindow (this, session);
                shown++;
                consider_idle ();
                ((Gtk.Widget) window).destroy.connect (() => {
                    shown--;
                    consider_idle ();
                });
                window.present ();
            });
            link.apps_changed.connect ((apps) => entries.update (apps));
            microphone = new Singularity.Privacy.DeviceAccess (application_id, "microphone");
            microphone.changed.connect ((allowed) => {
                if (recording && link != null) link.allow_microphone (allowed);
            });
            link.microphone_wanted.connect ((wanted) => {
                recording = wanted;
                consider_idle ();
                if (wanted) ask_microphone.begin ();
            });
            link.closed.connect ((error) => {
                if (error != null) warning ("%s", error.message);
                link = null;
                consider_idle ();
                release ();
            });
            try {
                link.start ();
            } catch (Error e) {
                link = null;
                throw e;
            }
            hold ();
        }
    }

    public int main (string[] args) {
        return new App ().run (args);
    }
}
