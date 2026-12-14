#!/bin/bash
#
# Orinially made by udo.klein@vgu.edu.vn

# Fail upon an error, unset variable or error in pipe
set -eu -o pipefail

# In case of silence error
trap 'echo "$0: exit code $? caught on line $LINENO" >&2' ERR
trap 'printf "\n[ script exited with code %d ]\n" "$?"' EXIT

: "${CONF_FILE:=${0%.sh}.conf}"

if [ -e "${CONF_FILE}" ]; then
	. ./"${CONF_FILE}"
else
	echo "Notice: Cannot found configuration file '${CONF_FILE}', using default values."
fi

emaillst="User_Emails.txt"
if [ ! -f $emaillst ]; then
	echo "Input file $emaillst not found!"
	exit 1
fi
echo
ipno=$(ifconfig "${NET_DEVICE-ens160}" | grep 'inet' | \
	grep -E -o "(25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.(25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.(25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.(25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)" | \
	head -n 1 | awk '{print $1}')
group="icd"
shell="/bin/bash"
logfile="AutoCreateUser.log"
date >>"$logfile"
stat_create=0 stat_skip=0 stat_exists=0

for email in $(<$emaillst); do
	echo --- >>"$logfile"
	username=$(echo "$email" | cut -d@ -f1)
	if [[ -z "$username" ]]; then
		echo "Empty line skipped" >>"$logfile"
		continue
	fi
	if [[ ${username:0:1} = "*" ]]; then
		echo "User $username skipped" >>"$logfile"
		: "$((stat_skip++))" # TODO: look for better looking, POSIX compatible syntax
		continue
	fi
	if [[ ${username:0:1} == [0-9] ]]; then
		username="vgustd."$username;
	fi
	if id -u "$username" >/dev/null 2>&1; then
		echo "User $username already exists" >>"$logfile"
		: "$((stat_exists++))" # TODO: look for better looking, POSIX compatible syntax
		continue
	fi
	homedir="/home/$username"
	pw="$(head /dev/urandom | tr -dc 'A-Za-z0-9!"#$%&'\''()*+,-./:;<=>?@[\]^_`{|}~' | head -c 12)"
	sudo useradd -g "$group" -s "$shell" -d "$homedir" -m "$username"
	echo "$username:$pw" | sudo chpasswd
	sudo chage -d 0 "$username"
	# make detect mountpoint for the home directory
	if grep '/home' /proc/mounts >/dev/null 2>&1; then
		home_mount="/home"
	else
		home_mount="/"
	fi
	cat >>"$logfile" <<EOL
User account $username:$group created.
Password: $pw
Home directory: $homedir
Shell: $shell
EOL
	if [ "${APPLY_QUOTA=yes}" ]; then
		sudo xfs_quota -x -c "limit ${QUOTA_LIMIT_STRING- bsoft=23g bhard=25g} $username" "$home_mount"
		sudo xfs_quota -x -c "report -bih" "$home_mount" | grep "$username" >>"$logfile"
		echo "Quota set for $username."  >>"$logfile"
	 fi
	: "${HOSTNAME=$(hostname)}"

	short_hostname="${HOSTNAME#EEIT-}"
	short_hostname="${short_hostname%-SRV}" # maybe there's a better way than this
	# Is there a better way than to source this? We only need PRETTY_NAME
	test -e /etc/os-release && . /etc/os-release

	echo "Account setup complete. Sending email to ${email}..." >>"$logfile"
	# TODO find a diffrent flay that allows to set the name without place_holder@vgu.edu.vn
	# mail takes a whole 4-ish seconds to send an email synchronously, so `-S sendwait` might not be ideaL...
	mail -s "user account on VGU $short_hostname server" -b "${BCC_LIST-son.nt@vgu.edu.vn}" -r "$HOSTNAME Automatic Email <place_holder@vgu.edu.vn>" "$email" >/dev/null <<EOF
This email is automatically generated.

A user account has been created for you on VGU's server for the $short_hostname EDA tools. The $short_hostname server is a Linux machine running ${PRETTY_NAME-AlmaLinux (most likely)}. You can use Secure Shell (ssh) to connect to the server from the internal VGU staff or the wired LAN network. If you are connecting via the student/guest network or are outside VGU, you will need to use to the VGU Fortinet VPN. Contact your supervisor if you haven't heard anything about this, they should be able to get you an account. Those who are adversed to install the official client may choose to connect via the OpenConnect or OpenFortiVPN client as free-licensed alternatives.

The IP address of the Cadence server is:
	$ipno
Your user name is:
	$username
Your initial password is:
	$pw

Uppon you first successfull login with the above credentials, you will be asked to set a new password for the account. Please do so by following the prompt on your termnial/X2Go. Usually, the steps are as follow:
	1. type out the initial password, [Enter]
	2. type your new password, [Enter]
	3. type your new password again, [Enter]

Please note down your password somewhere, either digitally or physically; and do not share your account and/or password with anybody else. Any VGU user who has a legitimate need to use the EDA tools will be able to get a personal user account.

As a solution for providing a remote desktop on your local computer display, X2Go has been installed and configured on the server. In order to use X2Go, you need to install an X2Go client program on your local computer. Although various desktop managers are available on the Synopsys server (KDE, GNOME, Xfce, MATE, Cinnamon, LXQt), it is recommended to use Xfce with X2Go. Xfce is a lightweight desktop environment which is fast and low on system resources, while still being user friendly.

If you have some knowledge of UNIX/Linux networking and the X Window system, you can set up the use of X11 GUI applications on the remote Synopsys server yourself, by tunnelling the X11 data over the ssh connection. Plain "ssh -X" tunnelling is generally not recommended on non-wired connections, since the X11 traffic will be uncompressed and eating up quite a bit of bandwidth. X2Go does this compression automatically. There are a number of X Server programs for Windows for you to direct your X11 trafic into, such as Xming or Cygwin/X. Although Xming is a good product, recent versions are not free anymore and the licensing is not clear. Cygwin/X or other, similar alternatives are therefore suggested.

Some tools run as a command in a terminal shell, others need a GUI, but most tools can be executed both in a shell or with a GUI. Details will typically be provided later. If you need more help, lease provide information on what level of detail you need regarding the use of a remote Linux server, configuring an X11 GUI on a remote computer, and starting the tools.

For any questions and/or comments, you may reply to this email.
EOF
	echo "User $username created. Email sent to $email."
	: "$((stat_create++))" # TODO: look for better looking, POSIX compatible syntax

	sleep 0.75 # sanity/emotional support delay so google don't drop email in massive (40+) lists
done
echo +++ >>"$logfile"

echo "Created ${stat_create} user(s), ${stat_exists} laready exists, skipped ${stat_skip}."
exit 0
