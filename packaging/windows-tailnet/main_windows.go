package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"sync"
	"time"
	"unsafe"

	"github.com/tailscale/go-winio"
	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/svc"
)

const (
	serviceName = "MatchDeskTailnet"
	statusPipe  = "\\\\.\\pipe\\MatchDeskTailnet.Status"
	loginPipe   = "\\\\.\\pipe\\MatchDeskTailnet.Login"

	statusACL = "D:P(A;;GA;;;SY)(A;;GR;;;BA)(A;;GR;;;IU)"
	loginACL  = "D:P(A;;GA;;;SY)(A;;GR;;;BA)"
)

type tailnetService struct{}

func (tailnetService) Execute(_ []string, requests <-chan svc.ChangeRequest, changes chan<- svc.Status) (bool, uint32) {
	changes <- svc.Status{State: svc.StartPending, WaitHint: 10000}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	n := &node{status: nodeStatus{State: "Starting"}}
	stopControl, err := startControl(ctx, n)
	if err != nil {
		return true, 1
	}

	done := make(chan struct{})
	go func() {
		defer close(done)
		dir, err := stateDirectory()
		if err != nil {
			n.publish(nodeStatus{State: "Error", Error: fmt.Sprintf("access Tailnet state directory: %v", err)})
			return
		}
		n.run(ctx, dir)
	}()

	status := svc.Status{State: svc.Running, Accepts: svc.AcceptStop | svc.AcceptShutdown}
	changes <- status
	for request := range requests {
		switch request.Cmd {
		case svc.Interrogate:
			changes <- status
		case svc.Stop, svc.Shutdown:
			changes <- svc.Status{State: svc.StopPending, WaitHint: 15000}
			cancel()
			stopControl()
			<-done
			return false, 0
		}
	}
	cancel()
	stopControl()
	<-done
	return false, 0
}

func stateDirectory() (string, error) {
	root := os.Getenv("ProgramData")
	if !filepath.IsAbs(root) {
		return "", errors.New("ProgramData is unavailable")
	}
	dir := filepath.Join(root, serviceName)
	path, err := windows.UTF16PtrFromString(dir)
	if err != nil {
		return "", err
	}
	attrs, err := windows.GetFileAttributes(path)
	if err != nil {
		return "", err
	}
	if attrs&windows.FILE_ATTRIBUTE_DIRECTORY == 0 || attrs&windows.FILE_ATTRIBUTE_REPARSE_POINT != 0 {
		return "", errors.New("Tailnet state requires an installer-managed directory")
	}
	return dir, nil
}

func startControl(ctx context.Context, n *node) (func(), error) {
	status, err := winio.ListenPipe(statusPipe, &winio.PipeConfig{SecurityDescriptor: statusACL})
	if err != nil {
		return nil, err
	}
	login, err := winio.ListenPipe(loginPipe, &winio.PipeConfig{SecurityDescriptor: loginACL})
	if err != nil {
		_ = status.Close()
		return nil, err
	}

	var served sync.WaitGroup
	served.Go(func() { serveControl(status, func() nodeStatus { return n.snapshot() }) })
	served.Go(func() { serveControl(login, func() nodeStatus { return n.login(ctx) }) })
	return func() {
		_ = status.Close()
		_ = login.Close()
		served.Wait()
	}, nil
}

func serveControl(listener net.Listener, read func() nodeStatus) {
	for {
		conn, err := listener.Accept()
		if err != nil {
			return
		}
		reply := read()
		if err := conn.SetWriteDeadline(time.Now().Add(time.Second)); err == nil {
			_ = json.NewEncoder(conn).Encode(reply)
		}
		_ = conn.Close()
	}
}

func getControlReply(path string) (nodeStatus, error) {
	ctx, cancel := context.WithTimeout(context.Background(), loginTimeout+3*time.Second)
	defer cancel()
	conn, err := winio.DialPipeAccess(ctx, path, windows.GENERIC_READ)
	if err != nil {
		return nodeStatus{}, err
	}
	defer conn.Close()
	if err := verifyPipeServer(conn); err != nil {
		return nodeStatus{}, err
	}
	deadline, _ := ctx.Deadline()
	if err := conn.SetReadDeadline(deadline); err != nil {
		return nodeStatus{}, err
	}
	var status nodeStatus
	if err := json.NewDecoder(io.LimitReader(conn, 16<<10)).Decode(&status); err != nil {
		return nodeStatus{}, err
	}
	if path == loginPipe && status.URL != "" {
		if err := validateLoginURL(status.URL); err != nil {
			return nodeStatus{}, err
		}
	}
	return status, nil
}

func verifyPipeServer(conn net.Conn) error {
	pipe, ok := conn.(interface{ Fd() uintptr })
	if !ok {
		return errors.New("cannot verify the Tailnet control pipe")
	}
	var pid uint32
	if err := windows.GetNamedPipeServerProcessId(windows.Handle(pipe.Fd()), &pid); err != nil {
		return err
	}
	manager, err := windows.OpenSCManager(nil, nil, windows.SC_MANAGER_CONNECT)
	if err != nil {
		return err
	}
	defer windows.CloseServiceHandle(manager)
	name, err := windows.UTF16PtrFromString(serviceName)
	if err != nil {
		return err
	}
	service, err := windows.OpenService(manager, name, windows.SERVICE_QUERY_STATUS)
	if err != nil {
		return err
	}
	defer windows.CloseServiceHandle(service)
	var status windows.SERVICE_STATUS_PROCESS
	var needed uint32
	if err := windows.QueryServiceStatusEx(service, windows.SC_STATUS_PROCESS_INFO, (*byte)(unsafe.Pointer(&status)), uint32(unsafe.Sizeof(status)), &needed); err != nil {
		return err
	}
	if status.ProcessId == 0 || status.ProcessId != pid {
		return errors.New("the Tailnet control pipe does not belong to the MatchDesk Tailnet service")
	}
	return nil
}

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "Usage: MatchDeskTailnet.exe --service | status | login")
		os.Exit(2)
	}
	arg := os.Args[1]
	if arg == "--service" {
		if err := svc.Run(serviceName, tailnetService{}); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		return
	}

	var path string
	switch arg {
	case "status":
		path = statusPipe
	case "login":
		path = loginPipe
	default:
		fmt.Fprintln(os.Stderr, "Unknown MatchDesk Tailnet command.")
		os.Exit(2)
	}
	status, err := getControlReply(path)
	if err != nil {
		status = nodeStatus{State: "Unavailable", Error: err.Error()}
	}
	if err := json.NewEncoder(os.Stdout).Encode(status); err != nil {
		os.Exit(1)
	}
	if status.Error != "" {
		os.Exit(1)
	}
}
