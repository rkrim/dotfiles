#!/usr/bin/env bash
# ~/.git_user_setup.sh
# cspell:disable
#
# Ask for the Git author information and write it to ~/.gitconfig.user
# This file is included by ~/.gitconfig and is never tracked in the dotfiles
# Usage: ./git_user_setup.sh [--force]
#   --force: ask again even if the information is already set

# Include required libraries
source ./std.sh
source ./pretty-print.sh

user_config="$HOME/.gitconfig.user"

# prompt_value()
# Ask for a value, keeping the current one when the answer is empty
# Usage: prompt_value "Label" "current value"
prompt_value() {
	local answer
	read -rp "$1${2:+ [$2]}: " answer || return "$EXIT_FAILURE"
	printf '%s\n' "${answer:-$2}"
}

current_name=$(git config --file "$user_config" --get user.name 2> /dev/null)
current_email=$(git config --file "$user_config" --get user.email 2> /dev/null)
current_key=$(git config --file "$user_config" --get user.signingkey 2> /dev/null)

### Ask ###
if [[ -n "$current_name" && -n "$current_email" && "$1" != "--force" ]]; then
	echo "Git author information is already set in $user_config (use --force to change)"
	echo "Current Git author: $current_name <$current_email>"
elif [[ ! -t 0 ]]; then
	print_warning "No terminal to ask for the Git author information, run ./git_user_setup.sh later"
	exit "$EXIT_FAILURE"
else
	name=$(prompt_value "Name" "$current_name") || exit "$EXIT_FAILURE"
	email=$(prompt_value "Email" "$current_email") || exit "$EXIT_FAILURE"
	signing_key=$(prompt_value "GPG signing key ID (optional)" "$current_key") || exit "$EXIT_FAILURE"

	if [[ -z "$name" || "$email" != *@* ]]; then
		print_warning "A name and a valid email are required, nothing written"
		exit "$EXIT_FAILURE"
	fi

	git config --file "$user_config" user.name "$name" || exit "$EXIT_FAILURE"
	git config --file "$user_config" user.email "$email" || exit "$EXIT_FAILURE"
	if [[ -n "$signing_key" ]]; then
		git config --file "$user_config" user.signingkey "$signing_key" || exit "$EXIT_FAILURE"
	else
		git config --file "$user_config" --unset user.signingkey 2> /dev/null
	fi
	echo "Written to $user_config: $name <$email>"
fi
