# The GitHub board: the app Heracles is registered as on GitHub, which is
# "Heracles Notes" (https://github.com/apps/heracles-notes). Read by
# build-app.sh, which writes both values into the app's Info.plist, and by
# release.sh, which stops if a release build lacks them. Plain sh.
#
# Both are public. GitHub gives them to anyone who asks, signed in or not.
# Neither is a secret, and the app has none: it signs people in with a code
# they type at github.com, which needs the Client ID and nothing else. The
# registered app has no client secret, and its private key, if GitHub ever
# made it generate one, is not kept anywhere.
#
# The Client ID is what a sign-in is asked for with.
GITHUB_APP_CLIENT_ID="Iv23liGJ0qUUlE1FKYHT"

# The app's name in GitHub's addresses. The link for choosing repositories
# (https://github.com/apps/<slug>/installations/new) is built from it into
# every copy, so the app is not to be renamed on GitHub once a version with
# it has shipped: the copies already out would lead nowhere.
GITHUB_APP_SLUG="heracles-notes"
