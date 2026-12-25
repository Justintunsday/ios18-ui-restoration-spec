# vPhone 0.5.63 bottom edge on Windows

Tested with a single vphone-windows SDL window, 393 × 852 pt and the 23G90 test copy running ClassicUI 0.10.34. Set VPHONED_PY to the installed vphoned.py if it lives outside D:/vphone/app-0563.

* With the phone unlocked and an app fully open, run `py tools/vphone_home.py` for one upward gesture.
* For mouse input, start `pythonw tools/vphone_edge.pyw` after vPhone. Focus the guest window and drag up from the middle half of its bottom 18 pt. Right-click that strip to stop. The bridge also exits with the guest window. It does not install a startup task.
* The two local vtool.py copies import vphone_home.py for the home command and upward swipes starting in the bottom 10 pt. Other swipes retain their original QMP handling. Keep the helper next to vtool.py.

For automatic launch, run the following in the test VM launcher after QEMU starts. Use the QEMU process object for $p and the absolute path to tools/vphone_edge.pyw for $edgeScript. Scope this to the test VM and its default vsock port 4456.

    Start-Process -FilePath (Get-Command pythonw.exe).Source -ArgumentList '-B', ('"'+$edgeScript+'"'), '--pid', $p.Id -WindowStyle Hidden

The bridge waits up to five minutes for that SDL window and the guest RPC service. After a connection error, start a new drag. To verify, open Settings and drag from the home indicator with the mouse. Check for intermediate frames of the window shrinking toward Settings over the blurred icon grid.

## Evidence

On this guest, QMP absolute mouse motion scrolled Settings before a cut to the desktop. An input.touch down with edge=2 followed by unmarked events also failed. Carrying edge=2 on down, every move and up triggered the native gesture modifier, including its lift-off scale settings and 0.1527 icon target. Test builds collected these values separately. On release 0.10.34 the mouse test captured Settings shrinking over a blurred home screen. The scripted test captured Music shrinking toward its Dock icon.

22F76 and 23G90 both select row-specific layout, position and scale settings in SBGestureInitiatedIconZoomAnimationAttributesSwitcherModifier. These settings are distinct from wallpaperScaleSettings. This input fix leaves the animation engine unchanged. It does not establish frame-accurate parity or change touch handling on physical iPhones.
