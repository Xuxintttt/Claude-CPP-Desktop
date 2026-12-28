package keepawake

import "context"

func hold(ctx context.Context, ready func()) error {
	return holdProcess(ctx, ready, "/usr/bin/systemd-inhibit", "--what=sleep", "--mode=block", "--who=Claude C++", "--why=Claude C++ remote access", "--no-ask-password", "/bin/sh", "-c", waitForHost)
}
