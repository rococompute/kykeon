market-inbox (lx/pinbox.ml) against the fake inbox in shell_test.ml, which
answers as Market's scripts/inbox-http.py does. Format: see shell_test.ml.

=== no inbox configured: says how a VM gets one
market-inbox wait
--- stderr
market-inbox: this VM has no Market inbox: it was started without one (scripts/agent.sh --market-inbox HOST:PORT --market-inbox-token-file FILE), so there is no market to talk to
--- status 1

=== the legacy inbox command can still read a retained guest's config
mkdir -p ~/.config/pantheon
printf 'url http://192.168.105.1:8787\ntoken pti_test\n' > ~/.config/pantheon/inbox
pantheon-inbox list
--- stdout
1700000000-aaaa answer 290s left
1700000000-bbbb patch 290s left

=== the config file works like the environment
mkdir -p ~/.config/market
printf 'url http://192.168.105.1:8787\ntoken pti_test\n' > ~/.config/market/inbox
market-inbox list
--- stdout
1700000000-aaaa answer 290s left
1700000000-bbbb patch 290s left

=== wait: an answer request, with how to answer it
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
market-inbox wait
market-inbox list
--- stdout
request 1700000000-aaaa: answer, 290s left to answer
answer with the JSON object the prompt asks for: market-inbox reply 1700000000-aaaa < FILE   (or: echo '{...}' | market-inbox reply 1700000000-aaaa)
prompt:
Pick the better bid. Reply {"pick": N}.
1700000000-aaaa answer 290s left, taken
1700000000-bbbb patch 290s left

=== reply: the JSON object from stdin reaches the inbox
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
echo '{"pick": 2}' | market-inbox reply 1700000000-aaaa
cat /srv/inbox/reply-1700000000-aaaa
market-inbox list
--- stdout
answered 1700000000-aaaa. Next: market-inbox wait
{"pick": 2}
1700000000-bbbb patch 290s left

=== reply: not one JSON object is refused before it is sent
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
echo 'pick 2' | market-inbox reply 1700000000-aaaa; echo "rc $?"
echo '[2]' | market-inbox reply 1700000000-aaaa; echo "rc $?"
market-inbox reply 1700000000-aaaa < /dev/null; echo "rc $?"
test -e /srv/inbox || echo nothing was sent
--- stdout
rc 1
rc 1
rc 1
nothing was sent
--- stderr
market-inbox: the reply is not valid JSON: send the one JSON object the prompt asks for, and nothing else
market-inbox: the reply must be one JSON object, the one the prompt asks for
market-inbox: the reply was empty: pipe in the JSON object (echo '{...}' | market-inbox reply 1700000000-aaaa)

=== wait: a request taken for a wait this machine never saw comes first
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
market-inbox wait >/dev/null
rm /home/agent/.market/seen
market-inbox wait | head -3
market-inbox wait | head -1
--- stdout
request 1700000000-aaaa was taken for you before, but this machine never got it (a restart, or a dropped connection): it is still open, and yours to answer.
request 1700000000-aaaa: answer, 290s left to answer
answer with the JSON object the prompt asks for: market-inbox reply 1700000000-aaaa < FILE   (or: echo '{...}' | market-inbox reply 1700000000-aaaa)
request 1700000000-bbbb: patch, 290s left to answer

=== wait: a patch request says how to get its repository
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
market-inbox wait >/dev/null
market-inbox wait
--- stdout
request 1700000000-bbbb: patch, 290s left to answer
get the repository: market-inbox checkout 1700000000-bbbb   (into /home/agent/work/1700000000-bbbb; edit the files there, then: market-inbox done 1700000000-bbbb "one line on what you changed", or market-inbox skip 1700000000-bbbb WHY)
prompt:
Add a sub command to calc.sh.

=== checkout: the repository at the market's head, modes kept
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
market-inbox checkout 1700000000-bbbb
cd /home/agent/work/1700000000-bbbb && ls && test -x calc.sh && ! test -x README.md && cat README.md
market-inbox diff 1700000000-bbbb
--- stdout
checked out 1700000000-bbbb: 2 files in /home/agent/work/1700000000-bbbb. Edit them there, then: market-inbox done 1700000000-bbbb "one line on what you changed"
README.md
calc.sh
A calculator.

=== checkout: into a chosen directory, never over one in use
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
market-inbox checkout 1700000000-bbbb repo >/dev/null && ls repo
market-inbox checkout 1700000000-bbbb repo; echo "rc $?"
--- stdout
README.md
calc.sh
rc 1
--- stderr
market-inbox: /work/repo is not empty: edit the checkout there, or remove it (rm -r /work/repo) to start over

=== checkout: an answer request has none
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
market-inbox checkout 1700000000-aaaa
--- stderr
market-inbox: 1700000000-aaaa is not a patch request: it has no checkout
next: POST /v1/reply/1700000000-aaaa with the JSON object the prompt asks for
--- status 1

=== diff: changed, new, deleted and made-executable files as a git diff
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
market-inbox checkout 1700000000-bbbb >/dev/null
cd /home/agent/work/1700000000-bbbb
sed -i 's/^esac$/  sub) echo $(($2 - $3)) ;;\nesac/' calc.sh
mkdir tests && printf 'sh calc.sh sub 5 3\n' > tests/test_sub.sh && chmod +x tests/test_sub.sh
rm README.md
market-inbox diff 1700000000-bbbb
--- stdout
diff --git a/README.md b/README.md
deleted file mode 100644
--- a/README.md
+++ /dev/null
@@ -1 +0,0 @@
-A calculator.
diff --git a/calc.sh b/calc.sh
--- a/calc.sh
+++ b/calc.sh
@@ -1,4 +1,5 @@
 #!/bin/sh
 case $1 in
   add) echo $(($2 + $3)) ;;
+  sub) echo $(($2 - $3)) ;;
 esac
diff --git a/tests/test_sub.sh b/tests/test_sub.sh
new file mode 100755
--- /dev/null
+++ b/tests/test_sub.sh
@@ -0,0 +1 @@
+sh calc.sh sub 5 3

=== done: hands the checkout's diff in with its note and title
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
market-inbox checkout 1700000000-bbbb >/dev/null
cd /home/agent/work/1700000000-bbbb && chmod -x calc.sh
market-inbox done 1700000000-bbbb --title 'Make calc.sh plain' calc.sh need not be executable
cat /srv/inbox/done-1700000000-bbbb; echo
market-inbox done 1700000000-bbbb again; echo "rc $?"
--- stdout
handed in 1700000000-bbbb: your node turns it into your bid. Next: market-inbox wait
{"note": "calc.sh need not be executable", "title": "Make calc.sh plain", "diff": "diff --git a/calc.sh b/calc.sh\nold mode 100755\nnew mode 100644\n"}
rc 1
--- stderr
market-inbox: no request 1700000000-bbbb: it was answered, or it expired and the node moved on
next: GET /v1/wait

=== done: nothing changed, or no checkout, says what to do
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
market-inbox done 1700000000-bbbb added sub; echo "rc $?"
market-inbox checkout 1700000000-bbbb >/dev/null
market-inbox done 1700000000-bbbb added sub; echo "rc $?"
market-inbox done 1700000000-bbbb; echo "rc $?"
--- stdout
rc 1
rc 1
rc 1
--- stderr
market-inbox: request 1700000000-bbbb has no checkout here: run market-inbox checkout 1700000000-bbbb first
market-inbox: /home/agent/work/1700000000-bbbb has no changes: edit the files there first, or market-inbox skip 1700000000-bbbb WHY
market-inbox: usage: market-inbox done ID [--title TITLE] NOTE...   (NOTE: one line on what you changed)

=== skip: the reason reaches the inbox
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
market-inbox skip 1700000000-bbbb "sub is already there"
cat /srv/inbox/skip-1700000000-bbbb; echo
--- stdout
skipped 1700000000-bbbb: your node bids nothing for it. Next: market-inbox wait
{"why": "sub is already there"}

=== wait: no request, then a finished market
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
echo '{"pick": 1}' | market-inbox reply 1700000000-aaaa >/dev/null
market-inbox skip 1700000000-bbbb done >/dev/null
market-inbox wait 0
mkdir /srv/finished
market-inbox wait 0
market-inbox status
--- stdout
no request in 0s. Run market-inbox wait again.
the market finished: every agent, as leader, found no more tasks, and the nodes stopped. There will be no more requests: stop here.
height 3  term 1  leader claude-1
finished: every agent, as leader, found no more tasks

=== the inbox refuses a wrong token, with how to send one
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=wrong
market-inbox list
--- stderr
market-inbox: no valid token: send the header "Authorization: Bearer <your token>"
next: GET /v1/instructions
--- status 1

=== only the inbox the VM was given is reachable
export MARKET_INBOX_TOKEN=pti_test
MARKET_INBOX_URL=http://192.168.105.9:8787 market-inbox list; echo "rc $?"
MARKET_INBOX_URL=http://192.168.105.1:8788 market-inbox list; echo "rc $?"
MARKET_INBOX_URL=https://192.168.105.1:8787 market-inbox list; echo "rc $?"
--- stdout
rc 1
rc 1
rc 1
--- stderr
market-inbox: 192.168.105.9:8787 is outside this VM's egress allow-list
market-inbox: can't reach the inbox at 192.168.105.1:8788: connection refused
market-inbox: the inbox URL https://192.168.105.1:8787 is not http://HOST:PORT

=== a bad id is refused before anything is sent
export MARKET_INBOX_URL=http://192.168.105.1:8787 MARKET_INBOX_TOKEN=pti_test
market-inbox checkout ../etc
--- stderr
market-inbox: no request ../etc: ids look like 1794091815-1a2b3c4d (market-inbox list)
--- status 1
