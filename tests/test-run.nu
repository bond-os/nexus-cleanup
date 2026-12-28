use ./harness.nu *
use ../nexus-cleanup/run.nu *
use ../nexus-cleanup/api.nu *
use ../nexus-cleanup/config.nu *
use ../nexus-cleanup/version.nu [VERSION]

# A Nexus that serves one npm proxy holding four versions of one package.
def stub-fetch [--delete-status: int = 204, --record-deletes: string = ""]: nothing -> closure {
    let repos = [
        {name: "npm-proxy", format: "npm", type: "proxy"}
        {name: "npm-hosted", format: "npm", type: "hosted"}
    ]
    let items = ([ "1.0.0" "1.1.0" "2.0.0" "3.0.0" ] | each {|v| {
        id: $"w-($v)", repository: "npm-proxy", format: "npm", group: "", name: "w", version: $v
        assets: [{path: $"/w-($v).tgz", fileSize: 100, lastModified: "2026-01-01T00:00:00.000+00:00"}]
    }})
    {|req|
        if ($req.method == "DELETE") {
            if ($record_deletes | is-not-empty) { $"($req.url)\n" | save --append --raw $record_deletes }
            {status: $delete_status, body: {}}
        } else if ($req.url | str contains "/service/rest/v1/repositories/") {
            {status: 404, body: {}}
        } else if ($req.url | str contains "/service/rest/v1/repositories") {
            {status: 200, body: $repos}
        } else {
            {status: 200, body: {items: $items, continuationToken: null}}
        }
    }
}

def cfg [extra: record = {}]: nothing -> record {
    config resolve ({url: "https://nexus.test", repositories: ["npm-proxy"]} | merge $extra)
}

def client-for [fetch: closure]: nothing -> record {
    api client "https://nexus.test" --backoff 0ms --fetch $fetch
}

def run-with [config: record, fetch: closure]: nothing -> record {
    cleanup run $config (client-for $fetch)
}

const DATE_DIRS = '^/(?P<name>some_dir|some_other_dir)/(?P<version>[0-9]{8}(?:[^0-9./][^/]*)?)/'

# The components of the four oldest date directories: what `--keep 14` deletes.
def oldest-dirs []: nothing -> list<string> {
    ["some_dir/20250101" "some_dir/20250102" "some_other_dir/20240601" "some_other_dir/20240602"]
    | each {|d| ["app.tar.gz" "app.sha256" "docs/readme.txt"] | each {|f| $"raw-dates:/($d)/($f)" } }
    | flatten | sort
}

# A Nexus whose listing declares the synthetic date layout a raw hosted repository,
# beside a raw proxy that a `raw-*` pattern also matches. Deletion requests are
# logged; `fail_id` answers 403.
def hosted-fetch [log: string, --fail-id: string = ""]: nothing -> closure {
    let items = (open $"($env.FILE_PWD)/fixtures/raw/path-derived-layout.json" | get items)
    {|req|
        if $req.method == "DELETE" {
            $"($req.url)\n" | save --append --raw $log
            if ($fail_id | is-not-empty) and ($req.url | str ends-with $fail_id) {
                {status: 403, body: {message: "denied"}}
            } else {
                {status: 204, body: {}}
            }
        } else if ($req.url | str contains "/service/rest/v1/repositories/") {
            {status: 404, body: {}}
        } else if ($req.url | str contains "/service/rest/v1/repositories") {
            {status: 200, body: [
                {name: "raw-dates", format: "raw", type: "hosted"}
                {name: "raw-mirror", format: "raw", type: "proxy"}
            ]}
        } else if ($req.url | str contains "repository=raw-dates") {
            {status: 200, body: {items: $items, continuationToken: null}}
        } else {
            {status: 200, body: {items: [], continuationToken: null}}
        }
    }
}

def hosted-cfg [extra: record = {}]: nothing -> record {
    config resolve ({url: "https://nexus.test", repositories: ["raw-dates"], allow_hosted: true} | merge $extra)
}

def deleted-ids [log: string]: nothing -> list<string> {
    open --raw $log | str trim | lines | each {|u| $u | split row "/service/rest/v1/components/" | last } | sort
}

# Run against `hosted-fetch` in a subprocess, so stderr can be read. `settings` is
# merged over `hosted-cfg`. Returns the process's {stdout, stderr, exit_code}; stdout
# carries the run's outcome as JSON.
def hosted-subprocess [settings: record]: nothing -> record {
    let root = ($env.FILE_PWD | path dirname)
    let script = (mktemp -t "hosted-probe-XXXXXX.nu")
    [
        $"use ($root)/nexus-cleanup/run.nu *"
        $"use ($root)/nexus-cleanup/api.nu *"
        $"use ($root)/nexus-cleanup/config.nu *"
        $"let items = \(open '($env.FILE_PWD)/fixtures/raw/path-derived-layout.json' | get items\)"
        "let fetch = {|req|"
        "    if $req.method == 'DELETE' {"
        "        {status: 204, body: {}}"
        "    } else if ($req.url | str contains '/service/rest/v1/repositories/') {"
        "        {status: 404, body: {}}"
        "    } else if ($req.url | str contains '/service/rest/v1/repositories') {"
        "        {status: 200, body: [{name: 'raw-dates', format: 'raw', type: 'hosted'}, {name: 'raw-mirror', format: 'raw', type: 'proxy'}]}"
        "    } else if ($req.url | str contains 'repository=raw-dates') {"
        "        {status: 200, body: {items: $items, continuationToken: null}}"
        "    } else {"
        "        {status: 200, body: {items: [], continuationToken: null}}"
        "    }"
        "}"
        $"let config = \(config resolve \({url: 'https://n.test', repositories: ['raw-dates'], allow_hosted: true} | merge ($settings | to nuon)\)\)"
        "cleanup run $config (api client 'https://n.test' --backoff 0ms --fetch $fetch) | to json --raw | print"
    ] | str join "\n" | save --force $script
    let result = (^$nu.current-exe $script | complete)
    rm -f $script
    $result
}

run-suite "run" [
    # --- dry run is the default ---
    { name: "no deletion request is issued without --execute", run: {||
        let log = (mktemp -t "deletes-XXXXXX")
        let out = (run-with (cfg) (stub-fetch --record-deletes $log))
        assert equal (open --raw $log | str trim) ""
        rm -f $log
        assert equal $out.report.summary.mode "dry-run"
        assert equal $out.report.summary.counts.to_delete 3
        assert equal $out.report.summary.counts.deleted 0
    } }
    { name: "a run configured from a file is a dry run whatever the file sets", run: {||
        let log = (mktemp -t "deletes-XXXXXX")
        let file = (config load $"($env.FILE_PWD)/fixtures/config/full.yaml")
        let config = (with-env {NEXUS_URL: "", NEXUS_USERNAME: ""} {
            config resolve {repositories: ["npm-proxy"], keep: 1} --file $file
        })
        let out = (run-with $config (stub-fetch --record-deletes $log))
        assert equal (open --raw $log | str trim) ""
        rm -f $log
        assert equal $out.report.summary.mode "dry-run"
    } }
    { name: "no other flag implies execute", run: {||
        let log = (mktemp -t "deletes-XXXXXX")
        let config = (cfg {keep: 2, format: "csv", fail_on_skip: true, max_deletions: 100})
        run-with $config (stub-fetch --record-deletes $log)
        assert equal (open --raw $log | str trim) ""
        rm -f $log
    } }
    { name: "--execute deletes the planned components", run: {||
        let log = (mktemp -t "deletes-XXXXXX")
        let out = (run-with (cfg {execute: true}) (stub-fetch --record-deletes $log))
        let deleted = (open --raw $log | str trim | lines)
        assert equal ($deleted | length) 3
        rm -f $log
        assert equal $out.report.summary.mode "execute"
        assert equal $out.report.summary.counts.deleted 3
        assert equal $out.report.summary.bytes_reclaimed 300
    } }
    { name: "a dry run and an executing run agree on every decision", run: {||
        let dry = (run-with (cfg) (stub-fetch))
        let live = (run-with (cfg {execute: true}) (stub-fetch))
        let strip = {|rs| $rs | select component_id variant decision reason rank | sort-by component_id variant }
        assert equal (do $strip $dry.report.records) (do $strip $live.report.records)
        assert equal $dry.report.summary.counts.deleted 0
        assert equal $live.report.summary.counts.deleted 3
    } }

    # --- selection ---
    { name: "a non-proxy repository named explicitly is refused", run: {||
        let err = (try { run-with (cfg {repositories: ["npm-hosted"]}) (stub-fetch); null } catch {|e| $e })
        assert not equal $err null
        assert ($err.msg | str contains "hosted")
    } }
    { name: "a pattern matching nothing yields an empty report and success", run: {||
        let out = (run-with (cfg {repositories: [], pattern: "nothing-*"}) (stub-fetch))
        assert equal $out.exit_code $EXIT_OK
        assert equal $out.report.records []
        assert equal $out.report.summary.counts.components_total 0
        assert equal $out.report.summary.tool_version $VERSION
    } }
    { name: "a populated run's summary names the tool version", run: {||
        let out = (run-with (cfg) (stub-fetch))
        assert equal $out.report.summary.tool_version $VERSION
    } }
    { name: "a pattern selects only proxies", run: {||
        let out = (run-with (cfg {repositories: [], pattern: "npm-*"}) (stub-fetch))
        assert equal $out.report.summary.repositories ["npm-proxy"]
    } }

    # --- deletion cap ---
    { name: "an over-cap executing run deletes nothing and signals the cap", run: {||
        let log = (mktemp -t "deletes-XXXXXX")
        let out = (run-with (cfg {execute: true, max_deletions: 2}) (stub-fetch --record-deletes $log))
        assert equal (open --raw $log | str trim) ""
        rm -f $log
        assert equal $out.exit_code $EXIT_CAP
        assert equal $out.report.summary.counts.to_delete 3
        assert equal $out.report.summary.counts.deleted 0
    } }
    { name: "the proportional cap also trips", run: {||
        # 3 of 4 components planned for deletion is above a half share.
        let out = (run-with (cfg {execute: true, max_deletion_share: 0.5}) (stub-fetch))
        assert equal $out.exit_code $EXIT_CAP
    } }
    { name: "a plan within the cap proceeds", run: {||
        let out = (run-with (cfg {execute: true, max_deletions: 3, max_deletion_share: 0.9}) (stub-fetch))
        assert equal $out.exit_code $EXIT_OK
        assert equal $out.report.summary.counts.deleted 3
    } }
    { name: "the cap does not affect a dry run", run: {||
        let out = (run-with (cfg {max_deletions: 1}) (stub-fetch))
        assert equal $out.exit_code $EXIT_OK
        assert equal $out.report.summary.counts.to_delete 3
    } }

    # --- exit codes ---
    { name: "a clean run exits zero", run: {||
        assert equal (run-with (cfg) (stub-fetch) | get exit_code) $EXIT_OK
    } }
    { name: "deletion failures exit one, and every component is still reported", run: {||
        let out = (run-with (cfg {execute: true}) (stub-fetch --delete-status 403))
        assert equal $out.exit_code $EXIT_DELETION_FAILURES
        assert equal $out.report.summary.counts.failed 3
        assert equal $out.report.summary.counts.components_total 4
        assert equal ($out.report.records | length) 4
    } }
    { name: "an unreachable Nexus raises rather than reporting success", run: {||
        let fetch = {|req| {status: 503, body: {}} }
        assert error {|| cleanup run (cfg) (api client "https://n.test" --max-attempts 1 --backoff 0ms --fetch $fetch) }
    } }
    { name: "skipped groups are tolerated by default", run: {||
        let versions = ([ "1.0.0" "2.0.0" "latest" ] | each {|v| {
            id: $"w-($v)", repository: "npm-proxy", format: "npm", group: "", name: "w", version: $v
            assets: [{path: "/w", fileSize: 1}]
        }})
        let fetch = {|req|
            if ($req.url | str contains "/service/rest/v1/repositories/") {
                {status: 404, body: {}}
            } else if ($req.url | str contains "/service/rest/v1/repositories") {
                {status: 200, body: [{name: "npm-proxy", format: "npm", type: "proxy"}]}
            } else {
                {status: 200, body: {items: $versions, continuationToken: null}}
            }
        }
        let tolerated = (cleanup run (cfg) (client-for $fetch))
        assert equal $tolerated.exit_code $EXIT_OK
        assert equal $tolerated.report.summary.counts.skipped 3
        let fatal = (cleanup run (cfg {fail_on_skip: true}) (client-for $fetch))
        assert equal $fatal.exit_code $EXIT_SKIPPED
    } }

    # --- path-derived retention end to end through the run ---
    { name: "an executing path-derived run deletes exactly the oldest directories", run: {||
        let items = (open $"($env.FILE_PWD)/fixtures/raw/path-derived-layout.json" | get items)
        let log = (mktemp -t "deletes-XXXXXX")
        let fetch = {|req|
            if $req.method == "DELETE" {
                $"($req.url)\n" | save --append --raw $log
                {status: 204, body: {}}
            } else if ($req.url | str contains "/service/rest/v1/repositories/") {
                {status: 404, body: {}}
            } else if ($req.url | str contains "/service/rest/v1/repositories") {
                {status: 200, body: [{name: "raw-dates", format: "raw", type: "proxy"}]}
            } else {
                {status: 200, body: {items: $items, continuationToken: null}}
            }
        }
        let config = (config resolve {
            url: "https://nexus.test"
            repositories: ["raw-dates"]
            from_path: '^/(?P<name>some_dir|some_other_dir)/(?P<version>[0-9]{8}(?:[^0-9./][^/]*)?)/'
            version_scheme: "date"
            keep: 14
            execute: true
        })
        let out = (cleanup run $config (client-for $fetch))
        let deleted = (open --raw $log | str trim | lines | each {|u| $u | split row "/service/rest/v1/components/" | last } | sort)
        rm -f $log

        let expected = (["some_dir/20250101" "some_dir/20250102" "some_other_dir/20240601" "some_other_dir/20240602"]
            | each {|d| ["app.tar.gz" "app.sha256" "docs/readme.txt"] | each {|f| $"raw-dates:/($d)/($f)" } }
            | flatten | sort)
        assert equal $deleted $expected
        assert equal $out.exit_code $EXIT_OK
        assert equal $out.report.summary.counts.deleted 12

        # No request ever touched a semver-like or top-level file.
        for u in $deleted {
            assert not ($u =~ '3\.2\.|12345678|app-at-top-level')
        }
    } }

    # --- raw hosted repositories ---
    { name: "an executing run over a named raw hosted repository deletes exactly the oldest directories", run: {||
        let log = (mktemp -t "deletes-XXXXXX")
        let out = (run-with (hosted-cfg {from_path: $DATE_DIRS, version_scheme: "date", keep: 14, execute: true}) (hosted-fetch $log))
        let deleted = (deleted-ids $log)
        rm -f $log
        assert equal $deleted (oldest-dirs)
        assert equal $out.exit_code $EXIT_OK
        assert equal $out.report.summary.repositories ["raw-dates"]
        assert equal $out.report.summary.counts.deleted 12
        let outside = ($out.report.records | where reason == "outside-pattern" | get component_id)
        assert greater ($outside | length) 0
        for id in $outside { assert not ($id in $deleted) $id }
    } }
    { name: "a named raw hosted repository is refused without the opt-in", run: {||
        let log = (mktemp -t "deletes-XXXXXX")
        let err = (try { run-with (hosted-cfg {allow_hosted: false}) (hosted-fetch $log); null } catch {|e| $e })
        rm -f $log
        assert not equal $err null
        assert ($err.msg | str contains "--allow-hosted")
    } }
    { name: "without a path pattern nothing in a hosted repository is deleted, and stderr says why", run: {||
        let log = (mktemp -t "deletes-XXXXXX")
        let out = (run-with (hosted-cfg {execute: true}) (hosted-fetch $log))
        assert equal (open --raw $log | str trim) ""
        rm -f $log
        assert equal $out.exit_code $EXIT_OK
        assert equal ($out.report.records | get decision | uniq) ["keep"]
        assert equal ($out.report.records | length) 104

        let r = (hosted-subprocess {})
        assert equal $r.exit_code 0
        let lines = ($r.stderr | lines | where {|l| ($l | str contains "raw-dates") and ($l | str contains "--from-path") })
        assert equal ($lines | length) 1 $r.stderr
        assert equal ($r.stdout | from json | get exit_code) $EXIT_OK
    } }
    { name: "with a path pattern there is no such diagnostic", run: {||
        let r = (hosted-subprocess {from_path: $DATE_DIRS, version_scheme: "date", keep: 14})
        assert equal $r.exit_code 0
        assert not ($r.stderr | str contains "--from-path") $r.stderr
    } }
    { name: "a pattern matching a hosted repository excludes it, with a note to name it", run: {||
        let r = (hosted-subprocess {repositories: [], pattern: "raw-*"})
        assert equal $r.exit_code 0
        assert equal ($r.stdout | from json | get report.summary.repositories) ["raw-mirror"]
        let note = ($r.stderr | lines | where {|l| $l | str contains "excluding 'raw-dates'" })
        assert equal ($note | length) 1 $r.stderr
        assert ($note.0 | str contains "hosted")
        assert ($note.0 | str contains "by name")
    } }
    { name: "a failed deletion inside a directory leaves the others done and exits one", run: {||
        let log = (mktemp -t "deletes-XXXXXX")
        let failing = "raw-dates:/some_dir/20250101/app.sha256"
        let out = (run-with (hosted-cfg {from_path: $DATE_DIRS, version_scheme: "date", keep: 14, execute: true}) (hosted-fetch $log --fail-id $failing))
        let requested = (deleted-ids $log)
        rm -f $log
        assert equal $requested (oldest-dirs)
        assert equal $out.exit_code $EXIT_DELETION_FAILURES
        assert equal $out.report.summary.counts.deleted 11
        assert equal $out.report.summary.counts.failed 1
        let row = ($out.report.records | where component_id == $failing | first)
        assert equal $row.deleted false
        assert ($row.error | str contains "403")
        let siblings = ($out.report.records | where {|r| ($r.component_id | str starts-with "raw-dates:/some_dir/20250101/") and $r.component_id != $failing })
        assert equal ($siblings | get deleted | uniq) [true]
    } }

    # --- stdout hygiene ---
    { name: "the run itself writes nothing to stdout", run: {||
        # Driven as a subprocess so stdout and stderr can be captured apart.
        let root = ($env.FILE_PWD | path dirname)
        let script = (mktemp -t "stdout-probe-XXXXXX.nu")
        [
            $"use ($root)/nexus-cleanup/run.nu *"
            $"use ($root)/nexus-cleanup/api.nu *"
            $"use ($root)/nexus-cleanup/config.nu *"
            "let fetch = {|req|"
            "    if ($req.url | str contains '/service/rest/v1/repositories/') {"
            "        {status: 404, body: {}}"
            "    } else if ($req.url | str contains '/service/rest/v1/repositories') {"
            "        {status: 200, body: [{name: 'r', format: 'npm', type: 'proxy'}]}"
            "    } else {"
            "        {status: 200, body: {items: [], continuationToken: null}}"
            "    }"
            "}"
            "let config = (config resolve {url: 'https://n.test', repositories: ['r']})"
            "cleanup run $config (api client 'https://n.test' --backoff 0ms --fetch $fetch) | ignore"
        ] | str join "\n" | save --force $script
        let result = (^$nu.current-exe $script | complete)
        rm -f $script
        assert equal $result.exit_code 0
        assert equal $result.stdout ""
        assert ($result.stderr | str contains "nexus-cleanup:")
    } }
]

# Run a configuration fixture in a child process, so its stderr can be read, with a
# fetch that fails on any request. Returns the child's result with the run parsed.
def run-file [name: string, flags: record = {}]: nothing -> record {
    let script = (mktemp -t "disabled-run-XXXXXX.nu")
    let root = ($env.FILE_PWD | path dirname)
    [
        $"use ($root)/nexus-cleanup/run.nu *"
        $"use ($root)/nexus-cleanup/api.nu *"
        $"use ($root)/nexus-cleanup/config.nu *"
        "let fetch = {|req| error make {msg: $'unexpected request: ($req.method) ($req.url)'} }"
        $"let config = \(config resolve \({url: 'https://n.test'} | merge ($flags | to nuon)\) --file \(config load '($env.FILE_PWD)/fixtures/config/($name)'\)\)"
        "cleanup run $config (api client 'https://n.test' --max-attempts 1 --backoff 0ms --fetch $fetch) | to json --raw | print"
    ] | str join "\n" | save --force $script
    let result = (with-env {NEXUS_URL: "", NEXUS_USERNAME: "", NEXUS_PASSWORD: ""} { ^$nu.current-exe $script | complete })
    rm -f $script
    assert equal $result.exit_code 0 $result.stderr
    $result | insert out ($result.stdout | from json)
}

run-suite "run: disabled" [
    { name: "a disabled file makes no request, reports nothing and exits 0", run: {||
        let r = (run-file "disabled.yaml")
        assert equal $r.out.exit_code 0
        assert equal $r.out.report.records []
        assert equal $r.out.report.summary.disabled true
        assert equal $r.out.report.summary.mode "dry-run"
        assert equal $r.out.report.summary.repositories []
        assert equal $r.out.report.summary.counts.components_total 0
        assert ($r.stderr | str contains "disabled.yaml is disabled; nothing was done")
    } }
    { name: "run times are RFC 3339 with an offset in any time zone", run: {||
        for tz in ["UTC" "America/Sao_Paulo"] {
            let summary = (with-env {TZ: $tz} { run-file "disabled.yaml" }).out.report.summary
            for time in [$summary.started_at $summary.finished_at] {
                assert ($time =~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?[+-]\d{2}:\d{2}$') $time
            }
        }
    } }
    { name: "--execute does not override a disabled file, and the mode says it was asked for", run: {||
        let r = (run-file "disabled.yaml" {execute: true})
        assert equal $r.out.exit_code 0
        assert equal $r.out.report.summary.mode "execute"
        assert equal $r.out.report.summary.counts.deleted 0
        assert ($r.stderr | str contains "is disabled; nothing was done")
    } }
    { name: "a repository named on the command line does not override a disabled file", run: {||
        let r = (run-file "disabled.yaml" {repositories: ["npm-proxy"]})
        assert equal $r.out.exit_code 0
        assert equal $r.out.report.records []
        assert ($r.stderr | str contains "is disabled; nothing was done")
    } }
]
