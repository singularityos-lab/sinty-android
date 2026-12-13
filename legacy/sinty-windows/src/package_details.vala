namespace Sinty.Windows {

    public class PackageDetails : Object {
        public string package_name { get; construct; }
        public string label { get; construct; }
        public string version { get; construct; }
        public string[] permissions { get; construct; }
        public Bytes icon { get; construct; }

        public PackageDetails (string package_name, string label, string version, string[] permissions, Bytes icon) {
            Object (package_name: package_name, label: label, version: version, permissions: permissions, icon: icon);
        }

        public static PackageDetails read (string path) throws Error {
            var describer = new Subprocess.newv ({ "sinty-apk", "describe", path },
                SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
            Bytes output;
            Bytes errors;
            describer.communicate (null, null, out output, out errors);
            if (!describer.get_successful ()) {
                var said = ((string) errors.get_data ()).make_valid ((ssize_t) errors.get_size ()).strip ();
                throw new IOError.INVALID_DATA (said != "" ? said : _("This APK file is unreadable."));
            }
            unowned uint8[] data = output.get_data ();
            string[] fields = {};
            int at = 0;
            while (fields.length < 4) {
                int end = at;
                while (end < data.length && data[end] != 0) end++;
                if (end >= data.length) throw new IOError.INVALID_DATA (_("This APK file is unreadable."));
                fields += ((string) data[at:end]).make_valid (end - at);
                at = end + 1;
            }
            if (!Singularity.Remote.GuestLink.valid_package (fields[0])) {
                throw new IOError.INVALID_DATA (_("This file is not an Android app."));
            }
            string[] permissions = {};
            foreach (var line in fields[3].split ("\n")) {
                if (line.strip () != "") permissions += line.strip ();
            }
            return new PackageDetails (fields[0], fields[1].strip () != "" ? fields[1] : fields[0], fields[2],
                permissions, new Bytes (data[at:data.length]));
        }

        public string[] described_permissions () {
            string[] shown = {};
            foreach (var permission in permissions) {
                var said = describe (permission);
                if (said != null && !(said in shown)) shown += said;
            }
            return shown;
        }

        private static string? describe (string permission) {
            if (!permission.has_prefix ("android.permission.")) return null;
            switch (permission.substring ("android.permission.".length)) {
                case "INTERNET":
                    return _("Use the internet");
                case "CAMERA":
                    return _("Take pictures and record videos");
                case "RECORD_AUDIO":
                    return _("Record audio");
                case "ACCESS_FINE_LOCATION":
                case "ACCESS_COARSE_LOCATION":
                case "ACCESS_BACKGROUND_LOCATION":
                    return _("Know your location");
                case "READ_CONTACTS":
                case "WRITE_CONTACTS":
                case "GET_ACCOUNTS":
                    return _("Read and change your contacts");
                case "READ_CALENDAR":
                case "WRITE_CALENDAR":
                    return _("Read and change your calendar");
                case "READ_EXTERNAL_STORAGE":
                case "WRITE_EXTERNAL_STORAGE":
                case "MANAGE_EXTERNAL_STORAGE":
                case "READ_MEDIA_IMAGES":
                case "READ_MEDIA_VIDEO":
                case "READ_MEDIA_AUDIO":
                    return _("Read and change your files");
                case "BLUETOOTH_CONNECT":
                case "BLUETOOTH_SCAN":
                case "BLUETOOTH_ADVERTISE":
                case "NEARBY_WIFI_DEVICES":
                    return _("Find and connect to nearby devices");
                case "POST_NOTIFICATIONS":
                    return _("Show notifications");
                case "REQUEST_INSTALL_PACKAGES":
                    return _("Install other apps");
                case "REQUEST_DELETE_PACKAGES":
                    return _("Remove other apps");
                case "QUERY_ALL_PACKAGES":
                    return _("See the other apps you have");
                case "READ_PHONE_STATE":
                case "CALL_PHONE":
                case "READ_CALL_LOG":
                    return _("Make and manage calls");
                case "SEND_SMS":
                case "READ_SMS":
                case "RECEIVE_SMS":
                    return _("Send and read messages");
                case "BODY_SENSORS":
                case "ACTIVITY_RECOGNITION":
                    return _("Read your activity and body sensors");
                case "RECEIVE_BOOT_COMPLETED":
                    return _("Start when Android starts");
                default:
                    return null;
            }
        }
    }
}
