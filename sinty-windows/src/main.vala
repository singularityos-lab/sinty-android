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
        private uint start_source;
        private const uint IDLE_SECONDS = 300;
        private const uint GRACE_SECONDS = 60;
        private const uint START_SECONDS = 360;
        private GenericArray<LaunchDialog> launches = new GenericArray<LaunchDialog> ();
        private GenericArray<InstallDialog> installs = new GenericArray<InstallDialog> ();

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
            if (args.length >= 3 && args[1] == "--install") {
                for (int i = 2; i < args.length; i++) install (line.create_file_for_arg (args[i]));
                return 0;
            }
            if (args.length != 2 || args[1].has_prefix ("-")) {
                line.printerr ("usage: sinty-windows SOCKET\n       sinty-windows --start\n" +
                               "       sinty-windows --launch PACKAGE\n       sinty-windows --install FILE...\n");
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
            if (link != null && link.ready) {
                link.launch (package_name);
                return 0;
            }
            var dialog = new LaunchDialog (this, package_name, entries.label_of (package_name));
            launches.add (dialog);
            dialog.retry.connect (start_guest);
            watch (dialog, () => launches.remove (dialog));
            dialog.present ();
            start_guest ();
            return 0;
        }

        private void install (File package_file) {
            var path = package_file.get_path ();
            if (path == null) {
                InstallDialog.show_failure (this, _("%s is not a file on this computer.").printf (package_file.get_uri ()));
                return;
            }
            PackageDetails details;
            FileInputStream stream;
            try {
                details = PackageDetails.read (path);
                stream = package_file.read ();
            } catch (Error e) {
                InstallDialog.show_failure (this, e.message);
                return;
            }
            var dialog = new InstallDialog (this, details, stream);
            installs.add (dialog);
            dialog.retry.connect (start_guest);
            watch (dialog, () => installs.remove (dialog));
            dialog.present ();
            if (link != null && link.ready) {
                dialog.guest_ready (link);
                return;
            }
            start_guest ();
        }

        private delegate void Gone ();

        private void watch (Sit.Widget dialog, owned Gone gone) {
            busy++;
            consider_idle ();
            dialog.destroy.connect (() => {
                gone ();
                busy--;
                consider_idle ();
            });
        }

        private void start_guest () {
            if (link != null && link.ready) {
                run_pending ();
                return;
            }
            foreach (var dialog in installs) dialog.guest_starting ();
            foreach (var dialog in launches) dialog.guest_starting ();
            if (start_source == 0) start_source = Timeout.add_seconds (START_SECONDS, () => {
                start_source = 0;
                fail_pending (_("Android did not start in time."));
                if (machine != null && machine.running) machine.stop ();
                return Source.REMOVE;
            });
            if (starting || stopping || link != null) return;
            if (machine == null) {
                machine = Singularity.Remote.GuestMachine.find ("android");
                if (machine != null) machine.stopped.connect (guest_stopped);
            }
            if (machine == null) {
                entries.clear ();
                fail_pending (_("Android is not installed. Install it from the Store to open Android apps."));
                return;
            }
            starting = true;
            hold ();
            machine.start.begin (null, (obj, res) => {
                try {
                    machine.start.end (res);
                    serve (machine.heads_path);
                } catch (Error e) {
                    warning ("%s", e.message);
                    if (start_source != 0) fail_pending (_("Android could not start: %s").printf (e.message));
                }
                starting = false;
                release ();
            });
        }

        private void guest_ready () {
            if (link == null || !link.ready) return;
            if (start_source != 0) {
                Source.remove (start_source);
                start_source = 0;
            }
            run_pending ();
        }

        private void run_pending () {
            foreach (var dialog in installs) dialog.guest_ready (link);
            foreach (var dialog in launches) {
                link.launch (dialog.package_name);
                dialog.guest_opening ();
            }
            consider_idle ();
        }

        private void fail_pending (string message) {
            if (start_source != 0) {
                Source.remove (start_source);
                start_source = 0;
            }
            foreach (var dialog in installs) dialog.guest_failed (message);
            foreach (var dialog in launches) dialog.guest_failed (message);
            if (installs.length == 0 && launches.length == 0) tell (_("Android could not start"), message);
        }

        private void guest_stopped (int status) {
            bool waiting = start_source != 0;
            stopping = false;
            if (idle_source != 0) {
                Source.remove (idle_source);
                idle_source = 0;
            }
            if (link != null) link.stop ();
            if (waiting) fail_pending (_("Android stopped while it was starting."));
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

        private void tell (string title, string body) {
            var note = new Notification (title);
            note.set_body (body);
            send_notification (null, note);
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
                ((Sit.Widget) window).destroy.connect (() => {
                    shown--;
                    consider_idle ();
                });
                window.present ();
                while (launches.length > 0) launches[0].destroy ();
            });
            link.apps_changed.connect ((apps) => entries.update (apps));
            link.notify["ready"].connect (guest_ready);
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
            guest_ready ();
        }
    }

    public int main (string[] args) {
        return new App ().run (args);
    }
}
