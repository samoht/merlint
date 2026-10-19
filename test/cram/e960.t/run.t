E960 flags a tracked path whose name reads as a private credential to a tool
that judges a file by its name: an OS sandbox's deny list, a secret scanner.

No fixture path below is ever written under such a name: a page that created
secret.p12 would be refused by the sandbox it describes. The names go into the
index alone, through git update-index --cacheinfo, which is where the rule
reads the tracked files from.

  $ export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
  $ for d in bad good; do cp -RL $d $d.files && rm -rf $d && mv $d.files $d; done
  $ git -C bad init -q && git -C bad add -A
  $ git -C good init -q && git -C good add -A
  $ blob=$(git -C bad hash-object -w test/vectors/ossl.der)
  $ for p in ossl.p12 a.pfx id_rsa id_rsa.pub id_ed25519_test id_ecdsa OSSL.P12 ID_RSA; do
  >   git -C bad update-index --add --cacheinfo "100644,$blob,test/vectors/$p"
  > done

Each shape of the deny list is one arm, and each is read without regard to
case, as a filesystem that folds case hands the sandbox either spelling:

  $ merlint -r E960 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✗ Code Quality (8 total issues)
    [E960] Path named like a private credential (8 issues)
    An OS sandbox, a secret scanner or a reviewer reads a file by its name:
    ossl.p12 is a private key and its chain to each of them, whatever its bytes,
    and a sandbox that denies reads of such a path refuses every checkout of the
    tree that holds it. Rename the file to what it is (a test vector ossl.p12
    becomes ossl.der). The rule reads the basename, so a directory named pkcs12 or
    a source whose name contains id_rsa elsewhere is not judged.
    - bad/test/vectors/ID_RSA:1:0: test/vectors/ID_RSA is named id_rsa*, an SSH private key
    - bad/test/vectors/OSSL.P12:1:0: test/vectors/OSSL.P12 is named *.p12, a PKCS#12 key store
    - bad/test/vectors/a.pfx:1:0: test/vectors/a.pfx is named *.pfx, a PKCS#12 key store
    - bad/test/vectors/id_ecdsa:1:0: test/vectors/id_ecdsa is named id_ecdsa*, an SSH private key
    - bad/test/vectors/id_ed25519_test:1:0: test/vectors/id_ed25519_test is named id_ed25519*, an SSH private key
    - bad/test/vectors/id_rsa:1:0: test/vectors/id_rsa is named id_rsa*, an SSH private key
    - bad/test/vectors/id_rsa.pub:1:0: test/vectors/id_rsa.pub is named id_rsa*, an SSH private key
    - bad/test/vectors/ossl.p12:1:0: test/vectors/ossl.p12 is named *.p12, a PKCS#12 key store
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬────────────────────────────────────────────╮
  │ Category     │ Issues                                     │
  ├──────────────┼────────────────────────────────────────────┤
  │ Code Quality │ 8 (8 path named like a private credential) │
  ╰──────────────┴────────────────────────────────────────────╯
  
  
  Summary: ✗ 8 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E960` for the rule's description, hint, and good/bad examples.
  [1]

The rule reads a basename: a vector named for what it is, a directory named
p12 and a file whose name holds id_rsa after another word are not
credentials:

  $ merlint -r E960 good/
  Dune root: $TESTCASE_ROOT/good/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  Summary: ✓ 0 total issues (applied 1 rule)
  ✓ All checks passed!
