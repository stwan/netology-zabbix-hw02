# -*- mode: ruby -*-
# Adaptation of lecture slide 70: two agents, bridged network, shell provision.
require 'ipaddr'

server = ENV.fetch('ZABBIX_SERVER', '192.168.0.138')
ips = [ENV.fetch('ZABBIX_AGENT1_IP', '192.168.0.20'),
       ENV.fetch('ZABBIX_AGENT2_IP', '192.168.0.21')]
[server, *ips].each do |ip|
  raise "Use an IPv4 address: #{ip}" unless IPAddr.new(ip).ipv4? && !ip.include?('/')
end
raise 'Server and agent addresses must differ' unless [server, *ips].uniq.size == 3
machines = [ { name: 'subbotinsd-1', ip: ips[0] },
             { name: 'subbotinsd-2', ip: ips[1] } ]

Vagrant.configure('2') do |config|
  config.vm.box = 'bento/ubuntu-24.04'
  config.vm.synced_folder '.', '/vagrant'
  machines.each do |machine|
    config.vm.define machine[:name] do |node|
      node.vm.hostname = machine[:name]
      options = { ip: machine[:ip] }
      bridge = ENV['ZABBIX_BRIDGE']
      options[:bridge] = bridge if bridge && !bridge.empty?
      node.vm.network 'public_network', **options
      node.vm.provider 'virtualbox' do |vm|
        vm.name = machine[:name]
        vm.gui = false
        vm.memory = 1024
        vm.cpus = 1
      end
      node.vm.provision 'shell', path: 'zabbix-agent.sh',
        args: [machine[:name], machine[:ip], server], run: 'once'
    end
  end
end
