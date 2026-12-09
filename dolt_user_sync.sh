#!/usr/bin/env bash
# ~/.dolt_user_sync.sh
# cspell:disable
#
# Sync the Dolt global config with the Git author information
# Git is the source of truth: Dolt can't read ~/.gitconfig by itself

# Include required libraries
source ./std.sh
source ./pretty-print.sh

### Guard ###
if ! command -v dolt &> /dev/null; then
	print_warning "Dolt not found, skipping user sync"
	exit "$EXIT_FAILURE"
fi

user_name=$(git config --global --includes --get user.name)
user_email=$(git config --global --includes --get user.email)

if [[ -z "$user_name" || -z "$user_email" ]]; then
	print_warning "Git user.name/user.email not set, run ./git_user_setup.sh first"
	exit "$EXIT_FAILURE"
fi

# Older installs linked ~/.dolt into this checkout. Copy its state into a
# private directory before replacing that link, and keep the original files.
dolt_home="$HOME/.dolt"
repo_dolt_dir="$PWD/home_files/dolt"
if [[ -L "$dolt_home" && "$dolt_home" -ef "$repo_dolt_dir" ]]; then
	migration_dir=$(mktemp -d "$HOME/.dolt-migration.XXXXXXXX") || exit "$EXIT_FAILURE"
	if ! mkdir -m 700 "$migration_dir/state" || ! cp -pR "$dolt_home/." "$migration_dir/state"; then
		print_warning "Could not copy Dolt state. The original is still at '$dolt_home'"
		exit "$EXIT_FAILURE"
	fi
	mv "$dolt_home" "$migration_dir/original-link" || exit "$EXIT_FAILURE"
	if ! mv "$migration_dir/state" "$dolt_home"; then
		mv -n "$migration_dir/original-link" "$dolt_home"
		print_warning "Could not install the migrated Dolt state. The copy is at '$migration_dir'"
		exit "$EXIT_FAILURE"
	fi
	rm "$migration_dir/original-link"
	rmdir "$migration_dir"
fi

### Sync ###
dolt config --global --set user.name "$user_name" > /dev/null || exit "$EXIT_FAILURE"
dolt config --global --set user.email "$user_email" > /dev/null || exit "$EXIT_FAILURE"
dolt config --global --set metrics.disabled true > /dev/null || exit "$EXIT_FAILURE"

echo "Dolt user synced with Git: $user_name <$user_email>"
