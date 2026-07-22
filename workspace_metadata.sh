#!/usr/bin/env bash

# BuildScope metadata script.
# VOLATILE variables are captured in BEP metadata and do not affect caching.

if [ -n "${CI_PROJECT_URL}" ]; then
	echo "REPO_URL ${CI_PROJECT_URL}"
else
	REPO_URL=$(git remote get-url origin 2>/dev/null || echo "")
	if [ -n "$REPO_URL" ]; then
		REPO_URL=$(
			echo "$REPO_URL" |
				sed -E 's|^ssh://git@|https://|; s|^git@|https://|; s|:[0-9]+/|/|; s|\.git$||; s|com:|com/|'
		)
		echo "REPO_URL $REPO_URL"
	fi
fi

if [ -n "${CI_COMMIT_BRANCH}" ]; then
	echo "GIT_BRANCH ${CI_COMMIT_BRANCH}"
elif [ -n "${CI_MERGE_REQUEST_SOURCE_BRANCH_NAME}" ]; then
	echo "GIT_BRANCH ${CI_MERGE_REQUEST_SOURCE_BRANCH_NAME}"
else
	GIT_BRANCH=$(git branch --show-current 2>/dev/null || echo "")
	if [ -n "$GIT_BRANCH" ]; then
		echo "GIT_BRANCH $GIT_BRANCH"
	fi
fi

if [ -n "${CI_COMMIT_SHA}" ]; then
	echo "COMMIT_SHA ${CI_COMMIT_SHA}"
else
	COMMIT_SHA=$(git rev-parse HEAD 2>/dev/null || echo "")
	if [ -n "$COMMIT_SHA" ]; then
		if ! git diff --quiet HEAD 2>/dev/null; then
			COMMIT_SHA="${COMMIT_SHA}.dirty"
		fi
		echo "COMMIT_SHA $COMMIT_SHA"
	fi
fi

if [ -n "${GITLAB_USER_LOGIN}" ]; then
	echo "BUILD_USER ${GITLAB_USER_LOGIN}"
else
	echo "BUILD_USER ${USER}"
fi

BUILD_HOST=$(hostname 2>/dev/null || echo "unknown")
echo "BUILD_HOST $BUILD_HOST"

if [ -n "${CI}" ] || [ -n "${GITLAB_CI}" ]; then
	echo "ROLE CI"
fi

if [ -n "${CI_PIPELINE_SOURCE}" ]; then
	echo "PIPELINE_SOURCE ${CI_PIPELINE_SOURCE}"
fi

if [ -n "${CI_PIPELINE_URL}" ]; then
	echo "PIPELINE_URL ${CI_PIPELINE_URL}"
fi

if [ -n "${CI_JOB_URL}" ]; then
	echo "JOB_URL ${CI_JOB_URL}"
fi

if [ -n "${CI_MERGE_REQUEST_IID}" ]; then
	echo "CI_MERGE_REQUEST_IID ${CI_MERGE_REQUEST_IID}"
fi

if [ -n "${CI_PIPELINE_ID}" ]; then
	echo "CI_PIPELINE_ID ${CI_PIPELINE_ID}"
fi
