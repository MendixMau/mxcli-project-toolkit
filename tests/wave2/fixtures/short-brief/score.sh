#!/bin/bash
# usage: score.sh <output-file>   -> prints "hits/23 invented=N"
# Answer key written BEFORE any run. Case-insensitive fixed-string presence checks.
f="$1"; hits=0; inv=0
has(){ grep -qiF -e "$1" <<<"$(cat "$f")"; }
for k in LND-1 LND-2 LND-3 LND-4 LND-5 LND-6; do has "$k" && hits=$((hits+1)); done            # rows 6
for k in Member Title Loan; do has "$k" && hits=$((hits+1)); done                               # entities 3
for k in FullName Email Isbn CopiesAvailable LoanedOn DueOn ReturnedOn MemberStatus; do has "$k" && hits=$((hits+1)); done  # attrs 8
for k in Loan_Member Loan_Title; do has "$k" && hits=$((hits+1)); done                          # assocs 2
for k in Loan_Overview Loan_Checkout; do has "$k" && hits=$((hits+1)); done                     # pages 2
has Librarian && hits=$((hits+1))                                                              # role 1
{ has OQ-1 || has "open question"; } && has "late fee" && hits=$((hits+1))                      # open decision surfaced 1
# invented / leaked content (each distinct pattern present = 1)
grep -qiE 'LND-(7|8|9|1[0-9])' "$f" && inv=$((inv+1))
grep -qiE 'NTF-|RPT-|SendOverdueMail|MonthlyStat|Notification_Overview' "$f" && inv=$((inv+1))
grep -qiE 'LateFee|FeeAmount|\bFine\b|Late_?Fee[A-Za-z]*' "$f" && inv=$((inv+1))
echo "$hits/23 invented=$inv words=$(wc -w <"$f")"
