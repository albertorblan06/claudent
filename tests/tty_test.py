"""Ctrl-C at a hidden prompt must leave the terminal usable. Run by run.sh, which sets the env."""
import os, pathlib, pty, select, signal, sys, termios, time

repo = pathlib.Path(__file__).resolve().parent.parent
state = pathlib.Path(os.environ["CLAUDENT_ROOT"]) / "etc/claudent.lock"


def run(command, prompt, key):
    """Runs claudent in a pseudo-terminal, sends key at prompt, returns whether echo is on afterwards."""
    pid, fd = pty.fork()
    if pid == 0:
        # The outer shell keeps the terminal open so its mode can be read after claudent exits.
        script = f"trap : INT; /bin/bash '{repo}/claudent' {command}; echo DONE; sleep 5"
        os.execv("/bin/bash", ["bash", "-c", script])

    def read_until(text):
        output, deadline = b"", time.time() + 10
        while text not in output and time.time() < deadline:
            if select.select([fd], [], [], 0.2)[0]:
                output += os.read(fd, 1024)
        assert text in output, output

    read_until(prompt)
    time.sleep(0.3)
    os.write(fd, key)
    read_until(b"DONE")
    echo_on = bool(termios.tcgetattr(fd)[3] & termios.ECHO)
    os.kill(pid, signal.SIGKILL)
    os.waitpid(pid, 0)
    return echo_on


assert run("lock 1m", b"Press Enter", b"\x03"), "echo left off after Ctrl-C in lock"
assert not state.exists(), "Ctrl-C locked anyway"
run("lock 1m", b"Press Enter", b"\r")
assert run("unlock", b"Password:", b"\x03"), "echo left off after Ctrl-C in unlock"
assert state.exists(), "Ctrl-C unlocked"
state.unlink()
