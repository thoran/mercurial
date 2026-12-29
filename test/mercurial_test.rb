# test/mercurial_test.rb

require 'minitest/autorun'
require 'tmpdir'

$LOAD_PATH.unshift(File.expand_path('../lib', __dir__))
load File.expand_path('../bin/mercurial', __dir__)

FakeSwitches = Struct.new(:format, :verbose?)

describe 'mercurial' do
  before do
    @original_home = ENV['HOME']
    ENV['HOME'] = Dir.mktmpdir
    FileUtils.mkdir_p(wireguard_configs_path)
    @current_vpn_info = {}
    @switches = FakeSwitches.new
  end

  after do
    FileUtils.rm_rf(ENV['HOME'])
    ENV['HOME'] = @original_home
  end

  def write_config(filename, endpoint)
    filepath = File.join(wireguard_configs_path, filename)
    File.write(filepath, "[Interface]\nPrivateKey = fake\nDNS = 10.0.0.1\n\n[Peer]\nPublicKey = fake\nEndpoint = #{endpoint}\n")
    filepath
  end

  def use_config(filename)
    @current_vpn_info = {'wireguard_config_filepath' => File.join(wireguard_configs_path, filename), 'network_interface' => 'utun9'}
  end

  describe 'by country' do
    it 'reads the country from the endpoint, in either case' do
      write_config('vpn-1-abc.conf', 'vpnau10001.vpn.mega.nz:51820')
      write_config('vpn-2-def.conf', 'vpnsg10001.vpn.mega.nz:51820')
      _(named_wireguard_config('AU')).must_equal 'vpn-1-abc.conf'
      _(named_wireguard_config('au')).must_equal 'vpn-1-abc.conf'
    end

    it 'takes no notice of the domain or the extension in finding NZ' do
      write_config('vpn-1-abc.conf', 'vpnau10001.vpn.mega.nz:51820')
      write_config('AU.vpn.mega.nz.conf', 'AU.vpn.mega.nz:51820')
      write_config('vpn-2-def.conf', 'vpnnz10001.vpn.mega.nz:51820')
      write_config('NZ.vpn.mega.nz.conf', 'NZ.vpn.mega.nz:51820')
      _(matching_wireguard_configs('NZ').sort).must_equal ['NZ.vpn.mega.nz.conf', 'vpn-2-def.conf']
    end

    it 'reads the country from the filename where the endpoint has none' do
      write_config('AU.conf', '192.0.2.1:51820')
      write_config('au-2.conf', 'host.example.com:51820')
      write_config('AU3.conf', '192.0.2.3:51820')
      write_config('austria.conf', '192.0.2.4:51820')
      _(matching_wireguard_configs('AU').sort).must_equal ['AU.conf', 'AU3.conf', 'au-2.conf']
    end

    it 'gathers matches by endpoint and by filename together' do
      write_config('vpn-1-abc.conf', 'vpnau10001.vpn.mega.nz:51820')
      write_config('AU.conf', '192.0.2.1:51820')
      _(matching_wireguard_configs('AU').sort).must_equal ['AU.conf', 'vpn-1-abc.conf']
    end

    it 'prefers the endpoint where the filename disagrees' do
      write_config('AU.conf', 'vpnnz10001.vpn.mega.nz:51820')
      _(matching_wireguard_configs('AU')).must_equal []
      _(matching_wireguard_configs('NZ')).must_equal ['AU.conf']
    end
  end

  describe 'where several match' do
    before do
      write_config('vpn-1-abc.conf', 'vpnau10001.vpn.mega.nz:51820')
      write_config('vpn-2-def.conf', 'vpnau10002.vpn.mega.nz:51820')
      write_config('vpn-3-ghi.conf', 'vpnau10003.vpn.mega.nz:51820')
    end

    it 'leaves out the one in use' do
      use_config('vpn-2-def.conf')
      chosen = Array.new(200){named_wireguard_config('AU')}.uniq.sort
      _(chosen).must_equal ['vpn-1-abc.conf', 'vpn-3-ghi.conf']
    end

    it 'takes the one in use where it is the only match' do
      write_config('vpn-4-jkl.conf', 'vpnnz10001.vpn.mega.nz:51820')
      use_config('vpn-4-jkl.conf')
      _(named_wireguard_config('NZ')).must_equal 'vpn-4-jkl.conf'
    end
  end

  describe 'by filename' do
    it 'takes an exact filename, even the one in use' do
      write_config('vpn-1-abc.conf', 'vpnau10001.vpn.mega.nz:51820')
      write_config('vpn-1-abc.conf.conf', 'vpnau10002.vpn.mega.nz:51820')
      use_config('vpn-1-abc.conf')
      _(named_wireguard_config('vpn-1-abc.conf')).must_equal 'vpn-1-abc.conf'
    end

    it 'takes part of a filename, in either case' do
      write_config('Mullvad-1.conf', '192.0.2.1:51820')
      write_config('AU.conf', '192.0.2.2:51820')
      _(named_wireguard_config('mullvad')).must_equal 'Mullvad-1.conf'
    end

    it 'takes the filename from a path' do
      filepath = write_config('AU.conf', '192.0.2.1:51820')
      _(named_wireguard_config(filepath)).must_equal 'AU.conf'
    end
  end

  describe 'where nothing matches' do
    ['NZ', 'mullvad', '/nowhere/AU.conf'].each do |config|
      it "says so and exits 1 for #{config}" do
        write_config('AU.vpn.mega.nz.conf', 'vpnau10001.vpn.mega.nz:51820')
        error = nil
        output, _ = capture_io{error = _{named_wireguard_config(config)}.must_raise(SystemExit)}
        _(output).must_equal "#{config} not found.\n"
        _(error.status).must_equal 1
      end
    end

    it 'stops before the tunnel is taken down' do
      cleaned_up = false
      define_singleton_method(:check_for_wg_quick_program){}
      define_singleton_method(:cleanup_stuck_wg_quick_processes){cleaned_up = true}
      capture_io{_{switch(nil, config: 'NZ')}.must_raise(SystemExit)}
      _(cleaned_up).must_equal false
    end
  end

  describe 'endpoint_summary' do
    it 'gives the country, the endpoint, and the filename' do
      filepath = write_config('vpn-1-abc.conf', 'vpnau10001.vpn.mega.nz:51820')
      _(endpoint_summary(filepath)).must_equal 'AU: vpnau10001.vpn.mega.nz (vpn-1-abc.conf)'
    end

    it 'takes the country from the filename where the endpoint has none' do
      filepath = write_config('AU.conf', '192.0.2.1:51820')
      _(endpoint_summary(filepath)).must_equal 'AU: 192.0.2.1 (AU.conf)'
    end

    it 'leaves the country out where neither has one' do
      filepath = write_config('mullvad.conf', '[2001:db8::1]:51820')
      _(endpoint_summary(filepath)).must_equal '[2001:db8::1] (mullvad.conf)'
    end
  end

  describe 'up' do
    it 'says which endpoint it brought up, once it is up' do
      write_config('vpn-1-abc.conf', 'vpnau10001.vpn.mega.nz:51820')
      define_singleton_method(:`){|_command| ''}
      define_singleton_method(:load_wireguard_config){|_filepath| puts 'loaded'}
      define_singleton_method(:write_vpn_info){|**_vpn_info|}
      output, _ = capture_io{up(nil, 'vpn-1-abc.conf')}
      _(output).must_equal "loaded\nAU: vpnau10001.vpn.mega.nz (vpn-1-abc.conf)\n"
    end
  end

  describe 'switch' do
    before do
      write_config('vpn-1-abc.conf', 'vpnau10001.vpn.mega.nz:51820')
      write_config('vpn-2-def.conf', 'vpnnz10001.vpn.mega.nz:51820')
      write_config('vpn-3-ghi.conf', 'vpnsg10001.vpn.mega.nz:51820')
      use_config('vpn-1-abc.conf')
      @tunnel_up = true
      define_singleton_method(:check_for_wg_quick_program){}
      define_singleton_method(:cleanup_stuck_wg_quick_processes){@tunnel_up = false}
      define_singleton_method(:with_lock){|&block| block.call}
      define_singleton_method(:up?){@tunnel_up}
      define_singleton_method(:up){|_dns_servers, wireguard_config| @brought_up = wireguard_config}
    end

    it 'keeps the endpoint, the cleanup having taken the tunnel down' do
      switch(['1.1.1.1'], retain_endpoint: true)
      _(@brought_up).must_equal 'vpn-1-abc.conf'
    end

    it 'takes --config over --retain_endpoint' do
      switch(nil, config: 'NZ', retain_endpoint: true)
      _(@brought_up).must_equal 'vpn-2-def.conf'
    end

    it 'leaves the choice to up() where there is no endpoint to keep' do
      @current_vpn_info = {}
      switch(nil, retain_endpoint: true)
      _(@brought_up).must_be_nil
    end
  end

  describe 'run_command' do
    it 'shows nothing where the command succeeds' do
      output, error = capture_subprocess_io{_(run_command('echo out; echo err >&2')).must_equal true}
      _(output).must_equal ''
      _(error).must_equal ''
    end

    it 'shows the output where the command fails, and raises' do
      _, error = capture_subprocess_io{_{run_command('echo out; echo err >&2; exit 3')}.must_raise(RuntimeError)}
      _(error).must_equal "out\nerr\n"
    end

    it 'shows the output where the command fails and is not to raise' do
      _, error = capture_subprocess_io{_(run_command('echo err >&2; exit 3', raise_on_failure: false)).must_equal false}
      _(error).must_equal "err\n"
    end

    it 'does not wait upon what the command leaves running' do
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      run_command('sleep 3 &')
      _(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at).must_be :<, 2
    end

    it 'shows the command and its output where verbose' do
      @switches = FakeSwitches.new(nil, true)
      # Minitest's own run() hides Kernel#run here.
      define_singleton_method(:run){|*command, **options| Kernel.instance_method(:run).bind_call(self, *command, **options)}
      output, error = capture_subprocess_io{run_command('echo out; echo err >&2')}
      _(output).must_equal "echo out; echo err >&2\nout\n"
      _(error).must_equal "err\n"
    end
  end

  describe 'puts_if_verbose' do
    it 'says nothing unless verbose' do
      _{puts_if_verbose('Cleaning up...')}.must_be_silent
    end

    it 'says it where verbose' do
      @switches = FakeSwitches.new(nil, true)
      _{puts_if_verbose('Cleaning up...')}.must_output "Cleaning up...\n"
    end
  end

  describe 'take_down' do
    before do
      define_singleton_method(:up?){true}
      define_singleton_method(:down){}
    end

    it 'says that the VPN is down' do
      _{take_down}.must_output "The VPN is down.\n"
    end

    it 'says nothing where none was up' do
      define_singleton_method(:up?){false}
      _{take_down}.must_be_silent
    end
  end

  describe 'status' do
    before do
      @switches = FakeSwitches.new('json')
    end

    it 'gives the endpoint and the DNS servers in plain text' do
      @switches = FakeSwitches.new
      write_config('vpn-1-abc.conf', 'vpnau10001.vpn.mega.nz:51820')
      use_config('vpn-1-abc.conf')
      output, _ = capture_io{status}
      _(output).must_equal "AU: vpnau10001.vpn.mega.nz (vpn-1-abc.conf)\nDNS = 10.0.0.1\n"
    end

    it 'gives the country and the endpoint as JSON' do
      write_config('vpn-1-abc.conf', 'vpnau10001.vpn.mega.nz:51820')
      use_config('vpn-1-abc.conf')
      output, _ = capture_io{status}
      _(JSON.parse(output)['country']).must_equal 'AU'
      _(JSON.parse(output)['endpoint']).must_equal 'vpnau10001.vpn.mega.nz'
    end

    it 'gives null where neither the endpoint nor the filename has one' do
      write_config('mullvad.conf', '192.0.2.1:51820')
      use_config('mullvad.conf')
      output, _ = capture_io{status}
      _(JSON.parse(output).fetch('country')).must_be_nil
    end
  end
end
