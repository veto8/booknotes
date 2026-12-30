#!/bin/sh

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)

show_menu() {
  printf "%s\n" '  ┌─────┬──────────────────────────────────────────────┐'
  printf "%s\n" '  │  ID │ Description                                  │'
  printf "%s\n" '  ├─────┼──────────────────────────────────────────────┤'
  printf "%s\n" '  │     │ BUILD                                        │'
  printf "%s\n" '  │  1  │ Open in Xcode - generate the project         │'
  printf "%s\n" '  │  2  │ Build for the simulator                      │'
  printf "%s\n" '  ├─────┼──────────────────────────────────────────────┤'
  printf "%s\n" '  │     │ SETUP                                        │'
  printf "%s\n" '  │ 11  │ Check and install the build tools            │'
  printf "%s\n" '  ├─────┼──────────────────────────────────────────────┤'
  printf "%s\n" '  │     │ CLEANUP                                      │'
  printf "%s\n" '  │ 21  │ Remove the generated project and build       │'
  printf "%s\n" '  ├─────┼──────────────────────────────────────────────┤'
  printf "%s\n" '  │  0  │ Exit                                         │'
  printf "%s\n" '  └─────┴──────────────────────────────────────────────┘'
}

printf "\n  Booknotes iPhone - Task Runner\n\n"

while true; do
  show_menu
  printf "  Enter Task ID: "
  read -r task || exit 0
  case "$task" in
    0) printf "  Goodbye!\n"; exit 0 ;;
    1) sh "$SCRIPT_DIR/ask.d/open_xcode.sh" ;;
    2) sh "$SCRIPT_DIR/ask.d/build_simulator.sh" ;;
    11) sh "$SCRIPT_DIR/ask.d/requirements.sh" ;;
    21) sh "$SCRIPT_DIR/ask.d/clean.sh" ;;
    *) printf "  Unknown task: %s\n" "$task" ;;
  esac
  sleep 2
  printf "\n"
done
