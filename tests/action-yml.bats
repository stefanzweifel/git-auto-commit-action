#!/usr/bin/env bats

load '../node_modules/bats-support/load'
load '../node_modules/bats-assert/load'

ACTION_YML="${BATS_TEST_DIRNAME}/../action.yml"
ENTRYPOINT="${BATS_TEST_DIRNAME}/../entrypoint.sh"

_input_names() {
    awk '/^inputs:/{f=1;next} /^[a-z]/{f=0} f && /^  [a-z_]+:$/{print substr($1,1,length($1)-1)}' "$ACTION_YML"
}

_output_names() {
    awk '/^outputs:/{f=1;next} /^[a-z]/{f=0} f && /^  [a-z_]+:$/{print substr($1,1,length($1)-1)}' "$ACTION_YML"
}

@test "action.yml passes every input to entrypoint.sh as an INPUT_ environment variable" {
    local missing=()

    for name in $(_input_names); do
        local upper
        upper=$(echo "$name" | tr '[:lower:]' '[:upper:]')

        if ! grep -qF "        INPUT_${upper}: \${{ inputs.${name} }}" "$ACTION_YML"; then
            missing+=("$name")
        fi
    done

    assert_equal "${missing[*]}" ""
}

@test "every INPUT_ variable used in entrypoint.sh is mapped in action.yml" {
    local missing=()

    for var in $(grep -oE 'INPUT_[A-Z_]+' "$ENTRYPOINT" | sort -u); do
        # Arrays the script derives from inputs, not inputs themselves
        case "$var" in
            *_EXPANDED|*_ARRAY) continue ;;
        esac

        if ! grep -qE "^        ${var}: " "$ACTION_YML"; then
            missing+=("$var")
        fi
    done

    assert_equal "${missing[*]}" ""
}

@test "action.yml maps every output to the entrypoint step" {
    local missing=()

    for name in $(_output_names); do
        if ! grep -qF "    value: \${{ steps.git-auto-commit.outputs.${name} }}" "$ACTION_YML"; then
            missing+=("$name")
        fi
    done

    assert_equal "${missing[*]}" ""
}
