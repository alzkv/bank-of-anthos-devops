#cloud-config
hostname: k3s-node
users:
  - name: keayuo
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys:
      - ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDkwXIjNAh+/dxXZtj5+K2OzMfeYaOvXje1dsbYx3U0f3EgEI3kIvyP3nJHtcPvXwYpqH/WcQmshy+mgBIv9fFValPoZ03Nnv3TJZxwokeY2j03wQyUZ1WIib3fLfR3EPhdV8I+jb7UTLms4tyvh36p+v5wdWs3UaG0vXIJ5mmlhXrRjJPsvwZo+OmwP3RdvLIzDNmJ8RJR7zSuETIMV+O77UkNV2PZss+i/tdiPlA6dGMhtjLcY41KA1b2ZWLrbZHoRBW7ESDJQilOBmcmmFht8nVvWU1AXjBTI1yR4Oqr+9v6JqQg6US0LKPzmfzmG7YtRGQe3IUI4rdh9MvR2Nwe4L6ENJ8iCUFEwZHseuRZJQrwEU/AoH1Tx5kAJ8S2tmcDtlYGKH0Lzq/dgap2L+LZaQ+RD+gBMae0J22fSpIs6Ui0VJOzusvOGSTyxyv0P9vLjmYXdCUFaBJ3wf4DvrZ3dvDeN4Zb6nbnGwR8B8CpgycTzoDgNTi1x4z0HVNnx1wmQs2EFF9Id23hQLsbM1Rjn5QHka3kBB+/J0ExC/YkmjAWZbmxUZqBIet0HfXBkRTIJV8p0Q7w+fiP5AEKmVZoMsOOGCtus2HLojyLhkLM/Z7CWnSJJeUhA7mjoLZilSRppSn/f58n9NsXyJVhlBg/ZQeNFY8ZbLJN/Tl+EfARLw== keayuo@keayuo
package_update: true
packages:
  - qemu-guest-agent
