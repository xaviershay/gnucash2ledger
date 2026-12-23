require 'spec_helper'

describe G2L::Input do
  it 'parses regular transactions' do
    input = File.open("spec/fixtures/plain_transaction.xml").read
    output = G2L::Input.new(input).to_ledger
    with_entry(output,
      :description => "Plain Transaction",
      :date        => Date.new(2010, 5, 8),
      :reconciled  => false
    ) do |entry|
      entry.should have_transaction("Equity:Opening Balances", -100)
      entry.should have_transaction("Assets", 100)
    end
  end

  it 'parses reconciled transactions' do
    input = File.open("spec/fixtures/reconciled_transaction.xml").read
    output = G2L::Input.new(input).to_ledger
    with_entry(output,
      :description => "Reconciled Transaction",
      :date        => Date.new(2010, 5, 8),
      :reconciled  => true
    ) do |entry|
      entry.should have_transaction("Equity:Opening Balances", -100)
      entry.should have_transaction("Assets", 100)
    end
  end

  it 'parses commodities' do
    input = File.open("spec/fixtures/commodities.xml").read
    output = G2L::Input.new(input).to_ledger
    with_entry(output,
      :description => "Share purchase",
      :date        => Date.new(2010, 4, 25)
    ) do |entry|
      entry.should have_transaction("Equity", -1209.60)
      entry.should have_transaction("Brokerage", "120 BEN")
    end
  end

  it 'prints small amounts as plain decimals' do
    input = File.open("spec/fixtures/small_amount.xml").read
    output = G2L::Input.new(input).to_ledger
    output.should include("$0.000001")
    output.should include("$-0.000001")
    output.should_not =~ /e-/
  end

  it 'prints a total cost when a split commodity differs from the transaction currency' do
    input = File.open("spec/fixtures/multi_currency.xml").read
    output = G2L::Input.new(input).to_ledger
    output.should =~ /^  Assets:Bank\s+53\.0 NZD$/
    output.should =~ /^  Assets:Bitcoin\s+0\.0 XTS @@ 53\.0 NZD$/
  end

  it 'prints the absolute total cost for a non-zero quantity' do
    input = File.open("spec/fixtures/multi_currency.xml").read
    output = G2L::Input.new(input).to_ledger
    output.should =~ /^  Assets:Bitcoin\s+-1\.0 XTS @@ 53\.0 NZD$/
  end

  it 'prints the real commodity rather than a hardcoded dollar sign' do
    input = File.open("spec/fixtures/small_amount.xml").read
    G2L::Input.new(input.gsub('AUD', 'GBP')).to_ledger.should include("\u00a30.000001")
    G2L::Input.new(input.gsub('AUD', 'EUR')).to_ledger.should include("\u20ac0.000001")
    G2L::Input.new(input.gsub('AUD', 'USD')).to_ledger.should include("$0.000001")
    G2L::Input.new(input.gsub('AUD', 'NZD')).to_ledger.should include("0.000001 NZD")
  end

  it 'widens the account column for long account names' do
    input = File.open("spec/fixtures/long_account_name.xml").read
    lines = G2L::Input.new(input).to_ledger.lines.map(&:chomp)[1..-1]
    lines.size.should == 2
    lines.each {|l| l.should =~ /\S  +\S/ }
    columns = lines.map {|l| l.index(/(?<=\s)(-?\d)/) }
    columns.uniq.size.should == 1
    columns.first.should > 44
  end

  def with_entry(output, opts)
    entries = parse_entries(output)
    entry = entries.detect {|x|
      ret = true
      ret &&= x[:header][0] == opts[:date].strftime("%Y/%m/%d") if opts[:date]
      ret &&= ((x[:header][1] == '*') == opts[:reconciled]) if opts[:reconciled]
      ret &&= x[:header][2] == opts[:description] if opts[:description]
    }
    if entry.nil?
      opts = opts.merge(:date => opts[:date].to_s) if opts[:date]
      fail "\nCould not locate entry matching #{opts.inspect} in:\n" + output + "\n"
    end
    yield(entry[:raw])
  end

  def parse_entries(output)
    output.split("\n\n").map {|x| {
      :header => x.lines.to_a[0].match(/([^\s]*)\s(?:(\*)\s)?(.*)/).captures,
      :raw    => output
    }}
  end
end
