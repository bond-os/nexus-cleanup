use ./harness.nu *
use ../tools/record-fixtures.nu [PLACEHOLDER_HOST ALLOWED_REPOSITORIES]

# Guards the committed fixtures: a careless re-record must not leak the
# reference instance into the repository.

def fixture-files []: nothing -> list<string> {
    glob $"($env.FILE_PWD)/fixtures/**/*.json"
}

def all-text []: nothing -> string {
    fixture-files | each {|f| open --raw $f } | str join "\n"
}

def download-urls []: nothing -> list<string> {
    fixture-files
    | each {|f|
        let doc = (open $f)
        let items = ($doc.items? | default [])
        $items | each {|c| ($c.assets? | default []) | each {|a| $a.downloadUrl? | default "" } }
    }
    | flatten
    | flatten
    | where {|u| ($u | is-not-empty) }
}

def values-of [field: string]: nothing -> list<string> {
    # Built by concatenation: in an interpolated string `(` opens an expression,
    # which would swallow the regex group.
    let re = ('"' + $field + '": "(?P<v>[^"]*)"')
    all-text | parse --regex $re | get v | uniq | sort
}

# The repository of the synthetic layout, which exists on no instance.
const SYNTHETIC_REPOSITORIES = ["raw-dates"]

# Every repository a fixture names: in a listing, as a component's repository, in a URL.
def repository-names []: nothing -> list<string> {
    let listed = (fixture-files | each {|f|
        let doc = (open $f)
        if ($doc | describe --detailed | get type) == "record" {
            $doc.items? | default [] | each {|c| $c.repository? | default "" }
        } else {
            $doc | each {|r| $r.name? | default "" }
        }
    } | flatten)
    let linked = (all-text | parse --regex ($PLACEHOLDER_HOST + '/repository/(?P<v>[^/"]+)') | get v)
    $listed | append $linked | where {|n| $n | is-not-empty } | uniq | sort
}

run-suite "fixtures are clean" [
    { name: "there are fixtures to check, so this suite cannot pass vacuously", run: {||
        assert greater (fixture-files | length) 1
    } }
    { name: "redaction demonstrably ran", run: {||
        assert ((all-text) | str contains $PLACEHOLDER_HOST)
    } }
    { name: "fixtures name only the repositories allowed to be recorded", run: {||
        let extra = (repository-names | where {|n| $n not-in ($ALLOWED_REPOSITORIES | append $SYNTHETIC_REPOSITORIES) })
        assert equal $extra [] $"not in ALLOWED_REPOSITORIES: ($extra | str join ', ')"
    } }
    { name: "every allowed repository is recorded, so the list holds nothing unused", run: {||
        let recorded = (repository-names)
        assert equal ($ALLOWED_REPOSITORIES | where {|n| $n not-in $recorded }) []
    } }
    { name: "no uploader identity survives", run: {||
        assert equal (values-of "uploader") ["redacted-user"]
    } }
    { name: "no uploader IP survives", run: {||
        assert equal (values-of "uploaderIp") ["0.0.0.0"]
    } }
    { name: "no blob store name survives", run: {||
        assert equal (values-of "blobStoreName") ["redacted-blobstore"]
    } }
    { name: "no blob reference survives", run: {||
        # blobRef embeds the blob store name and its UUID.
        assert equal (values-of "blobRef") ["redacted-blobref"]
    } }
    { name: "the redaction placeholder only ever replaces a whole value", run: {||
        # Inside other text it means a short credential was substituted into
        # package names (pyproject-api became pyproject-REDACTED), or Nexus echoed
        # the password back. Either is worth reading before committing.
        let embedded = ((all-text) | parse --regex '(?P<v>"[^"]*REDACTED[^"]*")' | get v | where {|v| $v != '"REDACTED"' })
        assert equal $embedded []
    } }
    { name: "every downloadUrl points at the placeholder host", run: {||
        let hosts = (download-urls | each {|u| $u | url parse | get host } | uniq | sort)
        assert equal $hosts [$PLACEHOLDER_HOST]
    } }
    { name: "no authorization header was ever written to a fixture", run: {||
        # `http --full` echoes back the request's Authorization header; the
        # recorder must save response bodies only. Matched by shape, not by the
        # bare word: package names like microsoft.aspnetcore.authorization are
        # legitimate fixture content.
        let text = (all-text)
        assert equal ($text | parse --regex 'Basic [A-Za-z0-9+/]{8,}={0,2}' | length) 0
        assert equal ($text | parse --regex '(?i)"authorization"\s*:' | length) 0
        assert equal ($text | parse --regex '(?i)"name"\s*:\s*"authorization"' | length) 0
    } }
    { name: "fixtures are response bodies, not whole response records", run: {||
        for f in (fixture-files) {
            let doc = (open $f)
            if ($doc | describe --detailed | get type) == "record" {
                let cols = ($doc | columns)
                assert not ("headers" in $cols)
                assert not ("urls" in $cols)
            }
        }
    } }
]
