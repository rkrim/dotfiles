#!/usr/bin/env bash
# ~/.install_helper.sh
# cspell:disable
#
# Utilities to manage install and uninstall

# Include required libraries
source ./std.sh
source ./pretty-print.sh
source ./home_files/shell.utils

# brew_export_shell_environment
# Attempt to detect the right command path to export brew shell environments
#
brew_export_shell_environment() {
	# Brew is installed on different path following architecture
	# Check that brew exist in preferred location
	local BREW_CMD_X86_64="/usr/local/bin/brew"
	local BREW_CMD_ARM64="/opt/homebrew/bin/brew"

	if command -v "$BREW_CMD_X86_64" &> /dev/null; then
		eval "$($BREW_CMD_X86_64 shellenv)"
	elif command -v "$BREW_CMD_ARM64" &> /dev/null; then
		eval "$($BREW_CMD_ARM64 shellenv)"
	fi
}

# brew_register_taps()
# Register Homebrew taps and trust them for Homebrew tap-trust security
brew_register_taps() {
	if [[ $# -ne 1 || -z "$1" ]]; then
		echo "${FUNCNAME[0]}() :: bad_arguments"
		false
		return "$EXIT_FAILURE"
	fi

	declare -a taps=("${!1}")

	if [ ${#taps[@]} -eq 0 ]; then
		print_warning "No taps to register."
		return 0
	fi

	for tap in "${taps[@]}"; do
		brew tap "$tap"
		if brew trust --help &> /dev/null; then
			brew trust "$tap"
		fi
	done
}

# is_brew_package_installed()
# Check if a brew package is already installed
# brew command must be installed
# @param1 required, Package name, or package name with flags
# @param2+ optional, additional brew flags (e.g. --cask or --formula)
# @return: The version number of the package if its installed
function is_brew_package_installed {
	if [[ $# -lt 1 || -z "$1" ]]; then
		echo "${FUNCNAME[0]}() :: bad_arguments"
		false
		return "$EXIT_FAILURE"
	fi

	local -a package_tokens
	read -r -a package_tokens <<< "$1"
	package_tokens+=("${@:2}")
	local is_cask=0
	local is_formula=0
	local target_name=""

	for token in "${package_tokens[@]}"; do
		if [[ "$token" == "--cask" ]]; then
			is_cask=1
		elif [[ "$token" == "--formula" ]]; then
			is_formula=1
		elif [[ "$token" != -* ]]; then
			target_name="$token"
		fi
	done

	if [[ -z "$target_name" ]]; then
		false
		return 1
	fi

	# If the package is under homebrew/cask/..., treat as cask
	if [[ "$target_name" =~ ^homebrew/cask/ ]]; then
		is_cask=1
	fi

	# For checking installed versions, Homebrew list expects the token (basename)
	local check_name="${target_name##*/}"

	brew_command="brew"

	# If --cask is explicitly specified or implied, check cask only
	if [[ $is_cask -eq 1 ]]; then
		if result=$($brew_command list --cask --versions "$check_name" 2> /dev/null); then
			echo "$result" | head -n 1 | cut -d " " -f2
			true
			return 0
		fi
		false
		return 1
	fi

	# If --formula is explicitly specified, check formula only
	if [[ $is_formula -eq 1 ]]; then
		if result=$($brew_command list --formula --versions "$check_name" 2> /dev/null); then
			echo "$result" | head -n 1 | cut -d " " -f2
			true
			return 0
		fi
		false
		return 1
	fi

	# Check if it's a formula
	if result=$($brew_command list --versions "$check_name" 2> /dev/null); then
		echo "$result" | head -n 1 | cut -d " " -f2
		true
		return 0
	fi

	# Check if it's a cask
	if result=$($brew_command list --cask --versions "$check_name" 2> /dev/null); then
		echo "$result" | head -n 1 | cut -d " " -f2
		true
		return 0
	fi

	# If not found in either formulas or casks
	false
	return 1
}

# brew_package_install()
# Install a Brew package after Checking if already installed
# @param1 required, Package name, or package name with installation arguments
# @param2+ optional, additional brew install flags (e.g. --cask)
function brew_package_install {
	if [[ $# -lt 1 || -z "$1" ]]; then
		echo "${FUNCNAME[0]}() :: bad_arguments"
		return "$EXIT_FAILURE"
	fi

	brew_command="brew"
	package_name=$1
	shift
	local extra_flags=("$@")
	log_file="output.file"

	local -a package_tokens
	read -r -a package_tokens <<< "$package_name"
	package_tokens+=("${extra_flags[@]}")
	local target_name=""
	for token in "${package_tokens[@]}"; do
		if [[ "$token" != -* ]]; then
			target_name="$token"
			break
		fi
	done

	print_package_status "$package_name" "Processing" "$FG_COLOR_YELLOW" "Checking if already installed..."

	package_version=$(is_brew_package_installed "$package_name" "${extra_flags[@]}" 2> /dev/null)
	package_version_status=$?

	clear_line
	if [[ $package_version_status == 0 ]]; then
		print_package_status "$package_name" "Already Installed" "$FG_COLOR_LIGHT_GREEN" "Version $package_version\n" | tee -a $log_file
	else
		print_package_status "$package_name" "Processing" "$FG_COLOR_YELLOW" "Not Installed, installing..."

		# If installing from a third-party tap (e.g. user/repo/package), ensure tap is trusted
		# Skip official taps like homebrew/cask
		if [[ "$target_name" =~ ^([^/]+/[^/]+)/.+ && "$target_name" != homebrew/* ]]; then
			local tap_name="${BASH_REMATCH[1]}"
			if brew trust --help &> /dev/null; then
				brew trust "$tap_name" >> "$log_file" 2>&1 || true
			fi
		fi

		if $brew_command install "${package_tokens[@]}" >> "$log_file" 2>&1; then
			clear_line

			local success_msg=""
			if package_version=$(is_brew_package_installed "$package_name" "${extra_flags[@]}" 2> /dev/null); then
				success_msg="Version $package_version"
			fi

			print_package_status "$package_name" "Installation successful" "$FG_COLOR_LIGHT_GREEN" "$success_msg\n" | tee -a "$log_file"

		else
			clear_line
			print_package_status "$package_name" "Installation failed" "$FG_COLOR_LIGHT_RED" "\n" | tee -a "$log_file"
		fi
	fi
}

# brew_batch_install()
# Install a list of Brew packages
# @param1 required, an array of brew packages, or list of brew packages with installation arguments
# @param2+ optional, additional brew flags to pass to every package (e.g. --cask)
function brew_batch_install {
	if [[ $# -lt 1 || -z "$1" ]]; then
		echo "${FUNCNAME[0]}() :: bad_arguments"
		return "$EXIT_FAILURE"
	fi

	declare -a packages=("${!1}")
	shift
	local extra_flags=("$@")

	for package in "${packages[@]}"; do
		brew_package_install "$package" "${extra_flags[@]}"
	done
}

# mas_batch_install()
# Install a list of mas applications
# @param1 required, an array of mas app identifiers
function mas_batch_install {
	if [[ $# -ne 1 || -z "$1" ]]; then
		echo "${FUNCNAME[0]}() :: bad_arguments"
		return "$EXIT_FAILURE"
	fi

	declare -a packages=("${!1}")

	for package in "${packages[@]}"; do
		mas install "$package"
	done
}

# add_acceptable_shell()
# Add a shell path to acceptable login shells (chpass)
# @param1: required, shell path
# @param2: optional, switch parameter, if true: make shell the default one for the current user, default: false
function add_acceptable_shell {
	if [[ $# == 0 || $# -gt 2 || $1 == "" ]]; then
		echo "${FUNCNAME[0]}() :: bad_arguments"
		return "$EXIT_FAILURE"
	fi

	shell_path=$1
	make_default_shell=false
	if [[ -n $2 && ($2 == "default" || $2 == "true") ]]; then
		make_default_shell=true
	fi

	if [[ -n $shell_path ]] && ! grep -q "$shell_path" /etc/shells; then
		echo "$shell_path" | sudo tee -a /etc/shells

		# Change the current user default shell to the new one
		if $make_default_shell && command -v chsh &> /dev/null; then
			chsh -s "$shell_path"
		fi
	fi
}

# dotfiles_symlink()
# Create symbolic link for dotfiles found in arg 1, in home folder
# links are prefixed with '.'
# original files will be moved to a backup folder
function dotfiles_symlink {
	if [[ $# -ne 1 || -z "$1" ]]; then
		echo "${FUNCNAME[0]}() :: bad_arguments"
		return "$EXIT_FAILURE"
	fi

	files_location=$1
	working_directory=$(pwd)

	dotfiles_backup=".dotfiles.old"
	dotfiles=()
	if [ -d "$files_location" ] && [ "$(ls -A "$files_location")" ]; then
		for file_path in "$files_location"/*; do
			# Dolt owns its machine-specific state under ~/.dolt.
			[[ "$file_path" == home_files/dolt ]] && continue
			dotfiles+=("${file_path##*/}")
		done
	fi
	files_count=${#dotfiles[*]}

	if [[ $files_count -eq 0 || ($files_count -eq 1 && ${dotfiles[0]} == "") ]]; then
		echo >&2 "${FUNCNAME[0]}() :: No file found in provided dotfiles folder"
		return "$EXIT_FAILURE"
	fi

	# Create backup folder
	if [ ! -d ~/$dotfiles_backup ]; then
		if ! mkdir ~/$dotfiles_backup &> /dev/null; then
			echo >&2 "${FUNCNAME[0]}() :: Error: Can't create bakup folder, skipping simlink"
			return "$EXIT_FAILURE"
		fi
	fi

	files_location_path=$working_directory/$files_location
	link_count=0
	for file in "${dotfiles[@]}"; do
		file_path=$files_location_path/$file
		link_name=~/.$file

		# Skip if the link is the same
		if [[ -L $link_name && $(readlink "$link_name") == "$file_path" ]]; then
			continue
		fi

		# Try to move existing file to backup folder, skip current link if it fails
		if [ -e "$link_name" ]; then
			if ! mv -n "$link_name" ~/$dotfiles_backup &> /dev/null; then
				continue
			fi
		fi

		# echo "ln -s $file_path $link_name"
		if ln -s "$file_path" "$link_name" &> /dev/null; then
			link_count=$((link_count + 1))
		fi
	done

	# Remove backup folder if empty
	if [ -z "$(ls -A ~/$dotfiles_backup 2> /dev/null)" ]; then
		rm -rf ~/$dotfiles_backup
	fi

	if [[ $link_count != "$files_count" ]]; then
		print_warning "${FUNCNAME[0]}() :: Created '$link_count' links, while expecting '$files_count'"
		return "$EXIT_FAILURE"
	fi

	return "$EXIT_SUCCESS"
}

# Link TUIOS's native macOS config and preserve an existing config beside it.
function tuios_config_symlink {
	local source_path="$PWD/home_files/config/tuios/config.toml"
	local target_dir="$HOME/Library/Application Support/tuios"
	local target_path="$target_dir/config.toml"
	local backup_path="$target_path.bak"

	[[ -f "$source_path" ]] || return "$EXIT_FAILURE"
	[[ -L "$target_path" && "$(readlink "$target_path")" == "$source_path" ]] && return "$EXIT_SUCCESS"
	mkdir -p "$target_dir" || return "$EXIT_FAILURE"

	if [[ -e "$target_path" || -L "$target_path" ]]; then
		if [[ -e "$backup_path" || -L "$backup_path" ]]; then
			print_warning "TUIOS config backup already exists: '$backup_path'"
			return "$EXIT_FAILURE"
		fi
		mv "$target_path" "$backup_path" || return "$EXIT_FAILURE"
		ln -s "$source_path" "$target_path" && return "$EXIT_SUCCESS"
		mv -n "$backup_path" "$target_path"
		return "$EXIT_FAILURE"
	fi

	ln -s "$source_path" "$target_path"
}

# vscode_family_keybindings_symlink()
# Link VS Code-compatible macOS user keybindings to the tracked configuration.
# Existing files are preserved beside the original path with a .bak suffix.
function vscode_family_keybindings_symlink {
	local source_path

	source_path="$(pwd)/home_files/config/vscode/keybindings.json"

	if [[ ! -f "$source_path" ]]; then
		print_warning "${FUNCNAME[0]}() :: Source file not found: '$source_path'"
		return "$EXIT_FAILURE"
	fi

	local target_path
	for target_path in \
		"$HOME/Library/Application Support/Code/User/keybindings.json" \
		"$HOME/Library/Application Support/Antigravity IDE/User/keybindings.json"; do
		local backup_path="$target_path.bak"

		mkdir -p "$(dirname "$target_path")"

		if [[ -L "$target_path" && "$(readlink "$target_path")" == "$source_path" ]]; then
			continue
		fi

		if [[ -e "$target_path" || -L "$target_path" ]]; then
			if [[ -e "$backup_path" || -L "$backup_path" ]]; then
				print_warning "${FUNCNAME[0]}() :: Backup already exists: '$backup_path'"
				return "$EXIT_FAILURE"
			fi
			mv "$target_path" "$backup_path" || return "$EXIT_FAILURE"
		fi

		ln -s "$source_path" "$target_path" || return "$EXIT_FAILURE"
	done
}

# install_android_env()
# Install Android development environment packages using sdkmanager
# Checks for sdkmanager, sets ANDROID_HOME, fetches latest versions, and installs essential packages
function install_android_env {

	# Refresh tools version manager environment (for java detection)
	_init_mise bash

	if ! command -v sdkmanager &> /dev/null; then
		print_warning "sdkmanager not found. Skipping Android environment setup."
		return "$EXIT_FAILURE"
	fi

	# Check for Java (required by sdkmanager)
	if ! command -v java &> /dev/null; then
		print_warning "Java not found. Android SDK requires Java."
		return "$EXIT_FAILURE"
	fi

	# Define installation location
	if [[ -z "$ANDROID_HOME" ]]; then
		local default_android_root="$HOME/Library/Android/sdk"

		# Colors
		local color_yellow=$(txt_attr "$FG_COLOR_YELLOW")
		local color_red=$(txt_attr "$FG_COLOR_RED")
		local color_bold=$(txt_attr "$ATTR_BOLD")

		print_warning "ANDROID_HOME is not set."
		print_warning "Default installation location is: ${color_bold}$default_android_root${reset_all}"

		# Prompt user for confirmation
		while true; do
			echo -en "${color_yellow}Do you want to install Android SDK to the default location? (y/n): ${reset_all}"
			read -r yn
			case $yn in
				[Yy]* )
					android_sdk_root="$default_android_root"
					break;;
				[Nn]* )
					echo -e "${color_red}Installation aborted by user.${reset_all}"
					return "$EXIT_FAILURE";;
				* ) echo "Please answer yes or no.";;
			esac
		done
	else
		android_sdk_root="$ANDROID_HOME"
	fi

	echo "Using Android SDK Root: $android_sdk_root"

	# Determine latest versions
	echo "Determining latest Android SDK versions..."

	# Get list of all available packages
	# Note: --sdk_root is passed to ensure we list packages relevant to our target or generic ones correctly
	local sdk_list=$(sdkmanager --list --sdk_root="$android_sdk_root" 2>/dev/null)

	if [[ -z "$sdk_list" ]]; then
		print_warning "Failed to fetch SDK list (sdkmanager --list returned empty)."
	fi

	# Find latest build-tools
	local latest_build_tools=$(echo "$sdk_list" | grep -E "^\s*build-tools;[0-9]+(\.[0-9]+)*\s*\|" | awk '{print $1}' | sort -V | tail -1)
	if [[ -z "$latest_build_tools" ]]; then
		latest_build_tools="build-tools;37.0.0" # Fallback
		print_warning "Could not detect latest build-tools, using fallback: $latest_build_tools"
	else
		echo "Latest build-tools detected: $latest_build_tools"
	fi

	# Find latest platform
	local latest_platform=$(echo "$sdk_list" | grep -E "^\s*platforms;android-[0-9]+(\.[0-9]+)?\s*\|" | awk '{print $1}' | sort -V | tail -1)
	if [[ -z "$latest_platform" ]]; then
		latest_platform="platforms;android-36" # Fallback
		print_warning "Could not detect latest platform, using fallback: $latest_platform"
	else
		echo "Latest platform detected: $latest_platform"
	fi

	# Install essential Android SDK packages
	echo "Installing Android SDK packages to $android_sdk_root..."
	# yes | handles license acceptance
	# cmdline-tools handled by homebrew (install leads to duplicate)
	local install_output
	if ! install_output=$(yes | sdkmanager --sdk_root="$android_sdk_root" \
		"platform-tools" \
		"$latest_build_tools" \
		"$latest_platform" \
		"emulator" 2>&1); then
		print_warning "Error: Failed to install Android SDK packages."
		echo "$install_output" | grep -E "Warning:|Error:" >&2
		return "$EXIT_FAILURE"
	fi

	# Accept any remaining licenses
	echo "Accepting licenses..."
	yes | sdkmanager --licenses --sdk_root="$android_sdk_root" > /dev/null 2>&1
}
