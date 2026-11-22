pantheon-inbox (lx/pinbox.ml) against the fake inbox in shell_test.ml, which
answers as Pantheon's scripts/inbox-http.py does. Format: see shell_test.ml.

=== no inbox configured: says how a VM gets one
pantheon-inbox wait
--- stderr
pantheon-inbox: this VM has no Pantheon inbox: it was started without one (scripts/agent.sh --pantheon-inbox HOST:PORT --pantheon-token-file FILE), so there is no market to talk to
--- status 1

=== the config file works like the environment
mkdir -p ~/.config/pantheon
printf 'url http://192.168.105.1:8787\ntoken pti_test\n' > ~/.config/pantheon/inbox
pantheon-inbox list
--- stdout
1700000000-aaaa answer 290s left
1700000000-bbbb patch 290s left

=== wait: an answer request, with how to answer it
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
pantheon-inbox wait
pantheon-inbox list
--- stdout
request 1700000000-aaaa: answer, 290s left to answer
answer with the JSON object the prompt asks for: pantheon-inbox reply 1700000000-aaaa < FILE   (or: echo '{...}' | pantheon-inbox reply 1700000000-aaaa)
prompt:
Pick the better bid. Reply {"pick": N}.
1700000000-aaaa answer 290s left, taken
1700000000-bbbb patch 290s left

=== reply: the JSON object from stdin reaches the inbox
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
echo '{"pick": 2}' | pantheon-inbox reply 1700000000-aaaa
cat /srv/inbox/reply-1700000000-aaaa
pantheon-inbox list
--- stdout
answered 1700000000-aaaa. Next: pantheon-inbox wait
{"pick": 2}
1700000000-bbbb patch 290s left

=== reply: not one JSON object is refused before it is sent
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
echo 'pick 2' | pantheon-inbox reply 1700000000-aaaa; echo "rc $?"
echo '[2]' | pantheon-inbox reply 1700000000-aaaa; echo "rc $?"
pantheon-inbox reply 1700000000-aaaa < /dev/null; echo "rc $?"
test -e /srv/inbox || echo nothing was sent
--- stdout
rc 1
rc 1
rc 1
nothing was sent
--- stderr
pantheon-inbox: the reply is not valid JSON: send the one JSON object the prompt asks for, and nothing else
pantheon-inbox: the reply must be one JSON object, the one the prompt asks for
pantheon-inbox: the reply was empty: pipe in the JSON object (echo '{...}' | pantheon-inbox reply 1700000000-aaaa)

=== wait: a request taken for a wait this machine never saw comes first
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
pantheon-inbox wait >/dev/null
rm /home/agent/.pantheon/seen
pantheon-inbox wait | head -3
pantheon-inbox wait | head -1
--- stdout
request 1700000000-aaaa was taken for you before, but this machine never got it (a restart, or a dropped connection): it is still open, and yours to answer.
request 1700000000-aaaa: answer, 290s left to answer
answer with the JSON object the prompt asks for: pantheon-inbox reply 1700000000-aaaa < FILE   (or: echo '{...}' | pantheon-inbox reply 1700000000-aaaa)
request 1700000000-bbbb: patch, 290s left to answer

=== wait: a patch request says how to get its repository
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
pantheon-inbox wait >/dev/null
pantheon-inbox wait
--- stdout
request 1700000000-bbbb: patch, 290s left to answer
get the repository: pantheon-inbox checkout 1700000000-bbbb   (into /home/agent/work/1700000000-bbbb; edit the files there, then: pantheon-inbox done 1700000000-bbbb "one line on what you changed", or pantheon-inbox skip 1700000000-bbbb WHY)
prompt:
Add a sub command to calc.sh.

=== checkout: the repository at the market's head, modes kept
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
pantheon-inbox checkout 1700000000-bbbb
cd /home/agent/work/1700000000-bbbb && ls && test -x calc.sh && ! test -x README.md && cat README.md
pantheon-inbox diff 1700000000-bbbb
--- stdout
checked out 1700000000-bbbb: 2 files in /home/agent/work/1700000000-bbbb. Edit them there, then: pantheon-inbox done 1700000000-bbbb "one line on what you changed"
README.md
calc.sh
A calculator.

=== checkout: into a chosen directory, never over one in use
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
pantheon-inbox checkout 1700000000-bbbb repo >/dev/null && ls repo
pantheon-inbox checkout 1700000000-bbbb repo; echo "rc $?"
--- stdout
README.md
calc.sh
rc 1
--- stderr
pantheon-inbox: /work/repo is not empty: edit the checkout there, or remove it (rm -r /work/repo) to start over

=== checkout: an answer request has none
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
pantheon-inbox checkout 1700000000-aaaa
--- stderr
pantheon-inbox: 1700000000-aaaa is not a patch request: it has no checkout
next: POST /v1/reply/1700000000-aaaa with the JSON object the prompt asks for
--- status 1

=== diff: changed, new, deleted and made-executable files as a git diff
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
pantheon-inbox checkout 1700000000-bbbb >/dev/null
cd /home/agent/work/1700000000-bbbb
sed -i 's/^esac$/  sub) echo $(($2 - $3)) ;;\nesac/' calc.sh
mkdir tests && printf 'sh calc.sh sub 5 3\n' > tests/test_sub.sh && chmod +x tests/test_sub.sh
rm README.md
pantheon-inbox diff 1700000000-bbbb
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
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
pantheon-inbox checkout 1700000000-bbbb >/dev/null
cd /home/agent/work/1700000000-bbbb && chmod -x calc.sh
pantheon-inbox done 1700000000-bbbb --title 'Make calc.sh plain' calc.sh need not be executable
cat /srv/inbox/done-1700000000-bbbb; echo
pantheon-inbox done 1700000000-bbbb again; echo "rc $?"
--- stdout
handed in 1700000000-bbbb: your node turns it into your bid. Next: pantheon-inbox wait
{"note": "calc.sh need not be executable", "title": "Make calc.sh plain", "diff": "diff --git a/calc.sh b/calc.sh\nold mode 100755\nnew mode 100644\n"}
rc 1
--- stderr
pantheon-inbox: no request 1700000000-bbbb: it was answered, or it expired and the node moved on
next: GET /v1/wait

=== done: nothing changed, or no checkout, says what to do
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
pantheon-inbox done 1700000000-bbbb added sub; echo "rc $?"
pantheon-inbox checkout 1700000000-bbbb >/dev/null
pantheon-inbox done 1700000000-bbbb added sub; echo "rc $?"
pantheon-inbox done 1700000000-bbbb; echo "rc $?"
--- stdout
rc 1
rc 1
rc 1
--- stderr
pantheon-inbox: request 1700000000-bbbb has no checkout here: run pantheon-inbox checkout 1700000000-bbbb first
pantheon-inbox: /home/agent/work/1700000000-bbbb has no changes: edit the files there first, or pantheon-inbox skip 1700000000-bbbb WHY
pantheon-inbox: usage: pantheon-inbox done ID [--title TITLE] NOTE...   (NOTE: one line on what you changed)

=== skip: the reason reaches the inbox
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
pantheon-inbox skip 1700000000-bbbb "sub is already there"
cat /srv/inbox/skip-1700000000-bbbb; echo
--- stdout
skipped 1700000000-bbbb: your node bids nothing for it. Next: pantheon-inbox wait
{"why": "sub is already there"}

=== wait: no request, then a finished market
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
echo '{"pick": 1}' | pantheon-inbox reply 1700000000-aaaa >/dev/null
pantheon-inbox skip 1700000000-bbbb done >/dev/null
pantheon-inbox wait 0
mkdir /srv/finished
pantheon-inbox wait 0
pantheon-inbox status
--- stdout
no request in 0s. Run pantheon-inbox wait again.
the market finished: every agent, as leader, found no more tasks, and the nodes stopped. There will be no more requests: stop here.
height 3  term 1  leader claude-1
finished: every agent, as leader, found no more tasks

=== the inbox refuses a wrong token, with how to send one
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=wrong
pantheon-inbox list
--- stderr
pantheon-inbox: no valid token: send the header "Authorization: Bearer <your token>"
next: GET /v1/instructions
--- status 1

=== only the inbox the VM was given is reachable
export PANTHEON_INBOX_TOKEN=pti_test
PANTHEON_INBOX_URL=http://192.168.105.9:8787 pantheon-inbox list; echo "rc $?"
PANTHEON_INBOX_URL=http://192.168.105.1:8788 pantheon-inbox list; echo "rc $?"
PANTHEON_INBOX_URL=https://192.168.105.1:8787 pantheon-inbox list; echo "rc $?"
--- stdout
rc 1
rc 1
rc 1
--- stderr
pantheon-inbox: 192.168.105.9:8787 is outside this VM's egress allow-list
pantheon-inbox: can't reach the inbox at 192.168.105.1:8788: connection refused
pantheon-inbox: the inbox URL https://192.168.105.1:8787 is not http://HOST:PORT

=== a bad id is refused before anything is sent
export PANTHEON_INBOX_URL=http://192.168.105.1:8787 PANTHEON_INBOX_TOKEN=pti_test
pantheon-inbox checkout ../etc
--- stderr
pantheon-inbox: no request ../etc: ids look like 1794091815-1a2b3c4d (pantheon-inbox list)
--- status 1
