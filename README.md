<img src="booknotes.svg" alt="Booknotes" width="120">

# Booknotes for iPhone and iPad

Read books, mark passages, write notes and share them. No account, no AI, no ads.

## Features

- Opens epub, mobi, azw3, fb2 and cbz files without copy protection
- Finds and downloads free books from Project Gutenberg
- Select text, then **Note** or **Share quote**
- **My notes**: all notes of all books in one place, with search, edit and delete; share one, some or all
- Notes are saved in a SQLite database on the phone and stay there when the book is deleted
- Share chosen books with friends from phone to phone with [iroh](https://www.iroh.computer)
- ☰ at the top left for chapters, notes and books; ⋮ at the top right for text size, colors, help and contact

## Sharing with friends

1. ☰ → **Share my library**: enter your name, switch sharing on and choose the books
2. Your friend opens ☰ → **Friends** and scans your QR code, or pastes your invite
3. Your friend types your name in the library search, opens your library and taps **Get**

Both devices need an internet connection and Booknotes open. The connection is encrypted; when the devices cannot reach each other directly, it goes through the public iroh relays. Everyone with your invite can get the books you chose. Notes are not shared this way. Invites work between the iPhone, Android and desktop versions.

## Build

Needs a Mac with Xcode 16 and an iPhone or iPad with iOS 17.5 or newer.

```sh
./ask.sh
```

- Task 1 generates the Xcode project with XcodeGen and opens it
- Task 11 checks and installs the build tools

## License

GPL 3, see `LICENSE`. The page engine is [foliate-js](https://github.com/johnfactotum/foliate-js) (MIT), with zip.js (BSD 3-Clause) and fflate (MIT); their licenses are in `Booknotes/reader/foliate-js`. Sharing uses iroh (MIT or Apache 2.0).
