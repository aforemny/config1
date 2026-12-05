# Jujutsu (jj) repositories

Most of my repositories are jj repos, usually colocated with git (`git status`
then shows a detached HEAD -- that is normal). When the working directory is
inside one (`jj root` succeeds), load the `jj` skill before any version-control
operation or any change bigger than a line or two. Use jj, not git, for
anything that changes repository state, and do non-trivial changes in a jj
workspace under `~/s/.ws/`, as the skill describes.
