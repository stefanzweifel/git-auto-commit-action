#!/bin/bash

set -eu

if "$INPUT_DISABLE_GLOBBING"; then
    set -o noglob;
fi

_set_github_output() {
    local name=${1}
    local value=${2}

    # Check if $GITHUB_OUTPUT is available
    # (Feature detection will be removed in spring 2023)
    if [ -z ${GITHUB_OUTPUT+x} ]; then
        echo "::set-output name=$name::$value";
    else
        echo "$name=$value" >> $GITHUB_OUTPUT;
    fi
}

_log() {
    local level=${1}
    local message=${2}

    echo "::$level::$message";
}

_run_hook() {
    local name=${1}
    local snippet=${2:-}

    if [ -n "$snippet" ]; then
        _log "debug" "Running $name";
        eval "$snippet"
    fi
}

_main() {
    _check_if_git_is_available

    _switch_to_repository

    _check_if_is_git_repository

    _check_if_repository_is_in_detached_state

    _check_for_pull_request_target_trigger

    if "$INPUT_CREATE_GIT_TAG_ONLY"; then
        _log "debug" "Create git tag only";
        _set_github_output "create_git_tag_only" "true"

        if [ -n "$INPUT_TAG_NAME" ] || [ -n "$INPUT_TAGGING_MESSAGE" ]; then
            _run_hook "before_tag_hook" "$INPUT_BEFORE_TAG_HOOK"
            _tag_commit
            _run_hook "after_tag_hook" "$INPUT_AFTER_TAG_HOOK"
        else
            _tag_commit
        fi

        if ! "$INPUT_SKIP_PUSH"; then
            _run_hook "before_push_hook" "$INPUT_BEFORE_PUSH_HOOK"
        fi
        _push_to_github
        if ! "$INPUT_SKIP_PUSH"; then
            _run_hook "after_push_hook" "$INPUT_AFTER_PUSH_HOOK"
        fi
    elif _git_is_dirty || "$INPUT_SKIP_DIRTY_CHECK"; then

        _set_github_output "changes_detected" "true"

        _switch_to_branch

        _run_hook "before_add_hook" "$INPUT_BEFORE_ADD_HOOK"
        _add_files
        _run_hook "after_add_hook" "$INPUT_AFTER_ADD_HOOK"

        # Check dirty state of repo again using git-diff.
        # (git-diff detects better if CRLF of files changes and does NOT
        # proceed, if only CRLF changes are detected. See #241 and #265
        # for more details.)
        if [ -n "$(git diff --staged)" ] || "$INPUT_SKIP_DIRTY_CHECK"; then
            _run_hook "before_commit_hook" "$INPUT_BEFORE_COMMIT_HOOK"
            _check_for_new_gitlinks
            _local_commit
            _run_hook "after_commit_hook" "$INPUT_AFTER_COMMIT_HOOK"

            if [ -n "$INPUT_TAG_NAME" ] || [ -n "$INPUT_TAGGING_MESSAGE" ]; then
                _run_hook "before_tag_hook" "$INPUT_BEFORE_TAG_HOOK"
                _tag_commit
                _run_hook "after_tag_hook" "$INPUT_AFTER_TAG_HOOK"
            else
                _tag_commit
            fi

            if ! "$INPUT_SKIP_PUSH"; then
                _run_hook "before_push_hook" "$INPUT_BEFORE_PUSH_HOOK"
            fi
            _push_to_github
            if ! "$INPUT_SKIP_PUSH"; then
                _run_hook "after_push_hook" "$INPUT_AFTER_PUSH_HOOK"
            fi
        else
            _set_github_output "changes_detected" "false"

            echo "Working tree clean. Nothing to commit.";
        fi
    else
        _set_github_output "changes_detected" "false"

        echo "Working tree clean. Nothing to commit.";
    fi
}

_check_if_git_is_available() {
    if hash -- "$INPUT_INTERNAL_GIT_BINARY" 2> /dev/null; then
        _log "debug" "git binary found.";
    else
        _log "error" "git-auto-commit could not find git binary. Please make sure git is available."
        exit 1;
    fi
}

_switch_to_repository() {
    echo "INPUT_REPOSITORY value: $INPUT_REPOSITORY";
    cd "$INPUT_REPOSITORY";
}

_git_is_dirty() {
    echo "INPUT_STATUS_OPTIONS: ${INPUT_STATUS_OPTIONS}";
    _log "debug" "Apply status options ${INPUT_STATUS_OPTIONS}";

    echo "INPUT_FILE_PATTERN: ${INPUT_FILE_PATTERN}";
    read -r -a INPUT_FILE_PATTERN_EXPANDED <<< "$INPUT_FILE_PATTERN";

    # shellcheck disable=SC2086
    gitStatus="$(git status -s $INPUT_STATUS_OPTIONS -- ${INPUT_FILE_PATTERN_EXPANDED:+${INPUT_FILE_PATTERN_EXPANDED[@]}})";
    [ -n "$gitStatus" ]
}

_check_if_is_git_repository() {
    # `.git` is a file (not a directory) in submodules and linked worktrees.
    if [ -e ".git" ]; then
        _log "debug" "Repository found.";
    else
        _log "error" "Not a git repository. Please make sure to run this action in a git repository. Adjust the \`repository\` input if necessary.";
        exit 1;
    fi
}

_check_for_pull_request_target_trigger() {
    if "$INPUT_DISABLE_PULL_REQUEST_TARGET_TRIGGER_WARNING"; then
        return
    fi

    if [ "${GITHUB_EVENT_NAME:-}" = "pull_request_target" ]; then
        _log "warning" "git-auto-commit is running on a 'pull_request_target' event. This trigger can be a security risk: a malicious pull request could potentially exfiltrate your repository secrets. See https://docs.github.com/en/actions/reference/security/securely-using-pull_request_target and the 'pull_request_target' section in the git-auto-commit README (https://github.com/stefanzweifel/git-auto-commit-action#using-the-action-in-a-pull_request_target-workflow) for safer usage. Set 'disable_pull_request_target_trigger_warning: true' to suppress this warning.";
    fi
}

_check_if_repository_is_in_detached_state() {
    if [ -z "$(git symbolic-ref HEAD)" ]
    then
        _log "warning" "Repository is in a detached HEAD state. git-auto-commit will likely handle this automatically. To avoid it, check out a branch using the ref option in actions/checkout.";
    else
        _log "debug" "Repository is on a branch.";
    fi
}

_switch_to_branch() {
    echo "INPUT_BRANCH value: $INPUT_BRANCH";

    # Fetch remote to make sure that repo can be switched to the right branch.
    if "$INPUT_SKIP_FETCH"; then
        _log "debug" "git-fetch will not be executed.";
    else
        _log "debug" "git-fetch will be executed.";
        git fetch --depth=1;
    fi

    # If `skip_checkout`-input is true, skip the entire checkout step.
    if "$INPUT_SKIP_CHECKOUT"; then
        _log "debug" "git-checkout will not be executed.";
    elif [ -z "$INPUT_BRANCH" ] || [ "$INPUT_BRANCH" = "$(git symbolic-ref --short -q HEAD || true)" ]; then
        # Checking out the current branch is a no-op, except that it discards
        # an in-progress merge (MERGE_HEAD), e.g. `git merge --no-commit`.
        _log "debug" "Already on the target branch. git-checkout will not be executed.";
    else
        _log "debug" "git-checkout will be executed.";
        # Create new local branch if `create_branch`-input is true
        if "$INPUT_CREATE_BRANCH"; then
            # shellcheck disable=SC2086
            git checkout -B $INPUT_BRANCH --;
        else
            # Switch to branch from current Workflow run
            # shellcheck disable=SC2086
            git checkout $INPUT_BRANCH --;
        fi
    fi
}

_add_files() {
    echo "INPUT_ADD_OPTIONS: ${INPUT_ADD_OPTIONS}";
    _log "debug" "Apply add options ${INPUT_ADD_OPTIONS}";

    echo "INPUT_FILE_PATTERN: ${INPUT_FILE_PATTERN}";
    read -r -a INPUT_FILE_PATTERN_EXPANDED <<< "$INPUT_FILE_PATTERN";

    # shellcheck disable=SC2086
    git add ${INPUT_ADD_OPTIONS} ${INPUT_FILE_PATTERN:+"${INPUT_FILE_PATTERN_EXPANDED[@]}"};
}

# `git add` stages a directory that contains its own `.git` directory as a
# gitlink (mode 160000) instead of its files, prints a warning and exits 0.
# Refuse to commit gitlinks that are new or replace a file or directory.
# Updates to existing submodules (160000 -> 160000) are allowed.
_check_for_new_gitlinks() {
    if "$INPUT_ALLOW_NEW_GITLINKS"; then
        _log "debug" "allow_new_gitlinks is true. Skipping gitlink check.";
        return
    fi

    local newGitlinks
    # Raw line: ":oldmode newmode oldsha newsha status<TAB>path[<TAB>newpath]"
    newGitlinks="$(git diff --cached --raw --no-abbrev | awk -F'\t' '
        /^:/ {
            split($1, meta, " ")
            oldmode = substr(meta[1], 2)
            newmode = meta[2]
            if (newmode == "160000" && oldmode != "160000") {
                print (NF >= 3 ? $3 : $2)
            }
        }')";

    if [ -n "$newGitlinks" ]; then
        _log "error" "Refusing to commit new gitlink(s): $(echo "$newGitlinks" | paste -sd ',' - | sed 's/,/, /g'). git add staged a directory that contains its own .git directory as a reference to a commit (mode 160000) instead of its files. Remove the nested .git directory or exclude the path from file_pattern. Set allow_new_gitlinks to true if you meant to add a submodule.";
        exit 1;
    fi

    _log "debug" "No new gitlinks staged.";
}

_local_commit() {
    echo "INPUT_COMMIT_OPTIONS: ${INPUT_COMMIT_OPTIONS}";
    _log "debug" "Apply commit options ${INPUT_COMMIT_OPTIONS}";

    # shellcheck disable=SC2206
    INPUT_COMMIT_OPTIONS_ARRAY=( $INPUT_COMMIT_OPTIONS );

    echo "INPUT_COMMIT_USER_NAME: ${INPUT_COMMIT_USER_NAME}";
    echo "INPUT_COMMIT_USER_EMAIL: ${INPUT_COMMIT_USER_EMAIL}";
    echo "INPUT_COMMIT_MESSAGE: ${INPUT_COMMIT_MESSAGE}";
    echo "INPUT_COMMIT_AUTHOR: ${INPUT_COMMIT_AUTHOR}";

    git -c user.name="$INPUT_COMMIT_USER_NAME" -c user.email="$INPUT_COMMIT_USER_EMAIL" \
        commit -m "$INPUT_COMMIT_MESSAGE" \
        --author="$INPUT_COMMIT_AUTHOR" \
        ${INPUT_COMMIT_OPTIONS:+"${INPUT_COMMIT_OPTIONS_ARRAY[@]}"};

    _set_github_output "commit_hash" $(git rev-parse HEAD)
}

_tag_commit() {
    echo "INPUT_TAG_NAME: ${INPUT_TAG_NAME}"
    echo "INPUT_TAGGING_MESSAGE: ${INPUT_TAGGING_MESSAGE}"

    if [ -n "$INPUT_TAG_NAME" ] || [ -n "$INPUT_TAGGING_MESSAGE" ]; then
        INTERNAL_TAG=${INPUT_TAG_NAME:-$INPUT_TAGGING_MESSAGE}
        INTERNAL_TAGGING_MESSAGE=${INPUT_TAGGING_MESSAGE:-$INPUT_TAG_NAME}

        _log "debug" "Create tag $INTERNAL_TAG: $INTERNAL_TAGGING_MESSAGE"
        git -c user.name="$INPUT_COMMIT_USER_NAME" -c user.email="$INPUT_COMMIT_USER_EMAIL" tag -a "$INTERNAL_TAG" -m "$INTERNAL_TAGGING_MESSAGE"
    else
        echo "Neither tag nor tag message is set. No tag will be added.";
    fi
}

_push_to_github() {
    if "$INPUT_SKIP_PUSH"; then
        _log "debug" "git-push will not be executed.";
        return
    fi

    echo "INPUT_BRANCH value: $INPUT_BRANCH";

    echo "INPUT_PUSH_OPTIONS: ${INPUT_PUSH_OPTIONS}";
    _log "debug" "Apply push options ${INPUT_PUSH_OPTIONS}";

    # shellcheck disable=SC2206
    INPUT_PUSH_OPTIONS_ARRAY=( $INPUT_PUSH_OPTIONS );

    if [ -z "$INPUT_BRANCH" ]
    then
        # Only add `--tags` option, if `$INPUT_TAG_NAME` or `$INPUT_TAGGING_MESSAGE` is set
        if [ -n "$INPUT_TAG_NAME" ] || [ -n "$INPUT_TAGGING_MESSAGE" ]
        then
            _log "debug" "git push origin --tags";
            git push origin --follow-tags --atomic ${INPUT_PUSH_OPTIONS:+"${INPUT_PUSH_OPTIONS_ARRAY[@]}"};
        else
            _log "debug" "git push origin";
            git push origin ${INPUT_PUSH_OPTIONS:+"${INPUT_PUSH_OPTIONS_ARRAY[@]}"};
        fi

    else
        _log "debug" "Push commit to remote branch $INPUT_BRANCH";
        git push --set-upstream origin "HEAD:$INPUT_BRANCH" --follow-tags --atomic ${INPUT_PUSH_OPTIONS:+"${INPUT_PUSH_OPTIONS_ARRAY[@]}"};
    fi
}

_main
