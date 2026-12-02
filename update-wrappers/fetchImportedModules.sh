#!/usr/bin/env bash
# Makes the other JASP modules that the QML forms of a module import available, so jaspSyntax can load those forms.
#
# Usage: fetchImportedModules.sh [moduleDir] [cloneDir]
#
# A form can use the forms of another module with a relative import, e.g. jaspLearnStats/inst/qml/LSTnormDist.qml has
#   import "../../../jaspDistributions"
# In JASP that resolves to the installed jaspDistributions package next to the installed module; that package is the
# inst/ folder of the jaspDistributions repository (with its qmldir). A CI checkout only has the module itself, so the
# form cannot be loaded and its wrapper cannot be generated. For each such import whose target does not exist, this
# clones jasp-stats/<module> (default branch) into cloneDir and links its inst/ folder at the imported path.

set -euo pipefail

moduleDir=$(cd "${1:-.}" && pwd -P)
cloneDir="${2:-${RUNNER_TEMP:-/tmp}/imported-modules}"
mkdir -p "${cloneDir}"
cloneDir=$(cd "${cloneDir}" && pwd -P)
qmlDir="${moduleDir}/inst/qml"

if [ ! -d "${qmlDir}" ]; then
	echo "No inst/qml in ${moduleDir}, no imported modules to fetch."
	exit 0
fi

declare -A fetched=()

# The quoted (directory) imports of every form, as "<form>:import "<path>""; QML also allows single quotes
importPattern="^([^:]+):[[:space:]]*import[[:space:]]+[\"']([^\"']+)[\"']"
while IFS= read -r line; do
	[[ "${line}" =~ ${importPattern} ]] || continue
	form="${BASH_REMATCH[1]}"
	import="${BASH_REMATCH[2]}"

	case "${import}" in
		../*|./*) ;;
		*) continue ;;
	esac

	# The imported folder may not exist yet, its parent (e.g. the folder holding the module checkout) does
	name=$(basename "${import}")
	parent=$(cd "$(dirname "${form}")/$(dirname "${import}")" 2>/dev/null && pwd -P) || continue
	target="${parent}/${name}"

	# Only other JASP modules, outside this module: the module's own folders (e.g. "./common") are there already
	[[ "${name}" =~ ^jasp[A-Za-z0-9]+$ ]] || continue
	case "${target}" in "${moduleDir}"|"${moduleDir}"/*) continue ;; esac
	[ -e "${target}" ] && continue

	if [ -z "${fetched[${name}]:-}" ]; then
		echo "${form#"${moduleDir}"/} imports ${import}: cloning jasp-stats/${name}"
		rm -rf "${cloneDir:?}/${name}"
		git clone --quiet --depth 1 "https://github.com/jasp-stats/${name}.git" "${cloneDir}/${name}"
		if [ ! -f "${cloneDir}/${name}/inst/qmldir" ]; then
			echo "::warning::jasp-stats/${name} has no inst/qmldir, so the forms that import it may still not load."
		fi
		fetched[${name}]=1
	fi

	mkdir -p "$(dirname "${target}")"
	ln -sfn "${cloneDir}/${name}/inst" "${target}"
	echo "Linked ${target} to jasp-stats/${name} inst/"
done < <(grep -rEo --include='*.qml' "^[[:space:]]*import[[:space:]]+[\"'][^\"']+[\"']" "${qmlDir}" || true)

if [ ${#fetched[@]} -eq 0 ]; then
	echo "No module the forms import is missing."
fi
