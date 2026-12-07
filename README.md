# FFmpeg source for ZeroSkip

ZeroSkip, an audiobook player for the iPhone, plays WMA files with FFmpeg's WMA decoders. FFmpeg is licensed under the
GNU Lesser General Public License, version 2.1 or later; ZeroSkip uses it under the LGPLv2.1, linked dynamically: its
two libraries, libavcodec and libavutil, are separate frameworks inside the app, under their own names.

This repository is the source of that FFmpeg, exactly as it was built for the app:

- `ffmpeg-9.1.tar.xz`: FFmpeg 9.1 as released at https://ffmpeg.org/releases/, unmodified (sha256
  1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433), with FFmpeg's signature of it,
  `ffmpeg-9.1.tar.xz.asc`.
- `changes.diff`: the changes made to that source for the app. It is empty: there are none.
- `build_ffmpeg.sh`: the script that built the frameworks, with its configure line: only the WMA decoders, no GPL or
  non-free parts, shared libraries.
- `BUILD.txt`: what was built, when, and with which Xcode.
- `COPYING.LGPLv2.1`: the licence.

To build the frameworks again, on a Mac with Xcode:

    ./build_ffmpeg.sh ffmpeg-9.1.tar.xz Frameworks Headers

FFmpeg is a trademark of Fabrice Bellard, originator of the FFmpeg project. This repository is not part of the FFmpeg
project; FFmpeg itself is at https://ffmpeg.org.
