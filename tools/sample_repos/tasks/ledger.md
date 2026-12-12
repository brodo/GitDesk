# ledger

A small Go library for invoices. It is shared with colleagues through a server repository,
which is in the folder `server/ledger.git` beside it. Since you last worked on it, colleagues
have sent work of theirs to the server, and you have work of your own that is not on it yet.

1. Put the branch `feature/pdf-export` on the server, so that colleagues can see it.
2. A colleague is working on VAT rates on the server's branch `feature/vat-rates`. Get that
   branch here as a branch of your own that follows the server's.
3. Make `main` here and `main` on the server the same, holding both your commit and the
   colleagues' new ones.
4. The team calls the server `upstream`, not `origin`. Rename it here to match.
5. The commit "Drop the invoice footer" on `main` was a mistake. Undo it without rewriting the
   history, so that `main` on the server has the footer again.
