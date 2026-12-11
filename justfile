version := `cat VERSION`
app := ".build/glance.app"
info_plist := "Resources/Info.plist"

# `default` pipes `just --list` through a small stock-perl filter that clips long recipe
# docs to your terminal width (…) instead of wrapping. Self-contained — no external files;
# falls back to plain `just --list` where perl is absent. Edit the recipes below, not this.
# List available recipes
default:
    @if command -v perl >/dev/null 2>&1; then just --color always --list | perl -CS -Mutf8 -lpe 'BEGIN{($w)=`stty size 2>/dev/null </dev/tty`=~/ (\d+)/; $w||=100; $col=(-t STDOUT && !exists $ENV{NO_COLOR})} s/\e\[[0-9;]*m//g unless $col; (my $v=$_)=~s/\e\[[0-9;]*m//g; if(length($v)>$w){my($o,$n)=("",0); while(length && $n<$w-1){ if($col && s/^(\e\[[0-9;]*m)//){$o.=$1}else{s/^(.)//;$o.=$1;$n++} } $_=$o."…".($col?"\e[0m":"")}'; else just --list; fi

# Non-mutating pre-merge gate: shellcheck, no early-exit reader on a pipe, the unit tests
[group("check")]
gate: test
    shellcheck install.sh .githooks/pre-push
    @! grep -n '[|] grep -q' justfile || { echo "justfile: grep -q on a pipe can drop a match under pipefail; test the output instead"; exit 1; }

# Run the unit tests
[group("check")]
test:
    swift test

# Run the latency benchmarks (skipped in plain `test`)
[group("check")]
bench:
    GLANCE_BENCH=1 swift test --filter BenchmarkTests

# Run the tests matching FILTER up to N times, stopping at the first failure and printing its log
[group("check")]
flake filter n="100":
    #!/usr/bin/env bash
    set -euo pipefail
    swift build --build-tests
    log=$(mktemp -t glance-flake)
    for i in $(seq 1 {{n}}); do
        if ! swift test --skip-build --filter '{{filter}}' >"$log" 2>&1; then
            grep -E "error:|failed \(" "$log" || cat "$log"
            echo "failed on run $i of {{n}}; full log: $log"
            exit 1
        fi
        printf '\rpassed %d/%d' "$i" {{n}}
    done
    echo
    rm -f "$log"

# Render the comparison grid, viewer and hover previews off screen to PNGs in DIR
[group("check")]
snapshot dir:
    GLANCE_SNAPSHOT_DIR={{dir}} swift test --filter SnapshotTests

# Build the release binary
[group("build")]
build:
    swift build -c release

# Render Resources/AppIcon.icns and the README's icon.png from the Resources/icon.svg master
[group("build")]
icons:
    plate icon --icns Resources/AppIcon.icns --png 256:Resources/icon.png Resources/icon.svg

# Assemble .build/glance.app (version from VERSION, document types from --list-types, Sparkle embedded; signed with APPLE_SIGNING_IDENTITY, else the keychain's Developer ID, else ad-hoc)
[group("build")]
bundle: build
    #!/usr/bin/env bash
    set -euo pipefail
    rm -rf "{{app}}"
    mkdir -p "{{app}}/Contents/MacOS" "{{app}}/Contents/Resources" "{{app}}/Contents/Frameworks"
    cp .build/release/glance "{{app}}/Contents/MacOS/glance"
    install_name_tool -add_rpath @executable_path/../Frameworks "{{app}}/Contents/MacOS/glance"
    ditto .build/release/Sparkle.framework "{{app}}/Contents/Frameworks/Sparkle.framework"
    cp Resources/AppIcon.icns "{{app}}/Contents/Resources/AppIcon.icns"
    plist="{{app}}/Contents/Info.plist"
    cp "{{info_plist}}" "$plist"
    plutil -replace CFBundleShortVersionString -string "{{version}}" "$plist"
    plutil -replace CFBundleVersion -string "{{version}}" "$plist"
    for t in $(.build/release/glance --list-types); do
        plutil -insert CFBundleDocumentTypes.0.LSItemContentTypes -string "$t" -append "$plist"
    done
    # Inside-out: each nested Sparkle helper before the framework, the framework before the app.
    # Unset APPLE_SIGNING_IDENTITY → this Mac's Developer ID when the keychain has one: its designated
    # requirement is bundle id + team, stable across builds, so privacy grants (folder access) survive
    # a rebuild. An ad-hoc signature's is the cdhash — every rebuild is a new app to TCC.
    # awk reads every line (an early exit would SIGPIPE security and fail the pipe under pipefail),
    # and a security that fails falls back to ad-hoc signing.
    identity=${APPLE_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/"Developer ID Application: /&&!f{print $2;f=1}' || true)}
    ts=--timestamp; [ -n "${APPLE_SIGNING_IDENTITY:-}" ] || ts=--timestamp=none
    if [ -n "$identity" ]; then
        sign=(codesign --force --options runtime "$ts" --sign "$identity")
    else
        sign=(codesign --force --sign -)
    fi
    sparkle="{{app}}/Contents/Frameworks/Sparkle.framework"
    "${sign[@]}" "$sparkle/Versions/B/XPCServices/Installer.xpc"
    "${sign[@]}" --preserve-metadata=entitlements "$sparkle/Versions/B/XPCServices/Downloader.xpc"
    "${sign[@]}" "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle"
    "${sign[@]}" "{{app}}"

# Print the directory holding Sparkle's sign_update and generate_keys (resolving packages first)
[group("build")]
sparkle-bin:
    @swift package resolve >/dev/null
    @echo "{{justfile_directory()}}/.build/artifacts/sparkle/Sparkle/bin"

# Build and open glance on the given files/folders
[group("app")]
run *paths: bundle
    open -a "$PWD/{{app}}" {{paths}}

# Install to /Applications, register with Launch Services, and link `glance` onto the PATH
[group("app")]
install: bundle
    #!/usr/bin/env bash
    set -euo pipefail
    # Not reopened: a glance launched with no files is a modal Open panel that takes focus, and
    # a glance:// link or an opened file launches it anyway.
    just quit
    rm -rf /Applications/glance.app
    cp -R "{{app}}" /Applications/glance.app
    # the commit this build came from: lets the maintainer's release tooling tell whether a later release is newer before replacing it
    xattr -w com.lockyc.build-commit "$(git rev-parse HEAD)$([ -n "$(git status --porcelain)" ] && echo -dirty)" /Applications/glance.app
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/glance.app
    mkdir -p ~/.local/bin && ln -sf /Applications/glance.app/Contents/MacOS/glance ~/.local/bin/glance

# Quits any running glance, force-killing one still alive after 3s.
[private]
quit:
    #!/usr/bin/env bash
    killall glance 2>/dev/null || exit 0
    for _ in {1..30}; do pgrep -x glance >/dev/null || exit 0; sleep 0.1; done
    killall -9 glance 2>/dev/null
    while pgrep -x glance >/dev/null; do sleep 0.1; done

# Install, then make glance the default viewer for every image type except PDF
[group("app")]
make-default: install
    /Applications/glance.app/Contents/MacOS/glance --make-default
