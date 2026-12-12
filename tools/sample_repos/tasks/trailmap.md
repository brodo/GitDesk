# trailmap

The website of a walking club. Work on it goes on in several branches besides `main`.

1. The branch `fix/about-typo` is already part of `main`. Delete it.
2. Bring the search box that is being built on `feature/search` into `main`.
3. Nobody works on `experiment/old-layout` any more, but we want to keep it: rename it to
   `archive/old-layout`.
4. Bring dark mode, from `feature/dark-mode`, into `main`. Where the two clash, keep `main`'s
   new colours for the light scheme and dark mode's colours for the dark one, so that the site
   has both.
5. The fix to the footer's link to the contact page, made on `feature/dark-mode`, is needed on
   `release/1.1` as well. Put that fix alone on `release/1.1`, without the rest of dark mode.
