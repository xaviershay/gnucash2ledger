require 'nokogiri'
require 'date'
require 'bigdecimal'
require 'active_support'
require 'active_support/core_ext'

module G2L
  class Input
    attr_accessor :input

    # Commodities printed as a prefix symbol; anything else is printed as a
    # suffix commodity code (e.g. "53.0 NZD"). AUD stays "$" as it always has.
    CURRENCY_SYMBOLS = {
      "USD" => "$",
      "AUD" => "$",
      "GBP" => "£",
      "EUR" => "€"
    }

    DEFAULT_COLUMN_WIDTH = 44

    def initialize(input)
      self.input = input
    end

    def to_ledger
      doc = Nokogiri::XML(input)

      accounts = doc.xpath('//gnc:account').inject({}) do |all, account|
        id = account.xpath("act:id")[0].text
        parent = account.xpath("act:parent")[0]

        all.update(id => {
          :name      => account.xpath("act:name")[0].text,
          :commodity => account.xpath("act:commodity/cmdty:id")[0].try(:text),
          :parent    => parent ? parent.text : nil
        })
      end

      accounts = resolve_accounts(accounts)

      # Wide enough for the longest account name plus two spaces of padding.
      column_width = [
        accounts.values.map {|a| a[:name].length }.max.to_i + 2,
        DEFAULT_COLUMN_WIDTH
      ].max

      transactions = doc.xpath('//gnc:transaction').map do |transaction|
        {
          :date        => Date.parse(transaction.xpath("trn:date-posted/ts:date")[0].text),
          :description => transaction.xpath("trn:description")[0].text,
          :currency    => transaction.xpath("trn:currency/cmdty:id")[0].try(:text),
          :splits => transaction.xpath("trn:splits/trn:split").map {|split| {
            :account    => split.xpath("split:account")[0].text,
            :action     => split.xpath("split:action")[0].try(:text),
            :value      => parse_value(split.xpath("split:value")[0]),
            :quantity   => parse_value(split.xpath("split:quantity")[0]),
            :reconciled => split.xpath("split:reconciled-state")[0].text == 'y'
          }}
        }
      end

      # Generate output
      transactions.sort_by {|x| x[:date] }.map do |tx|
        (["%s %s%s" % [
          tx[:date].strftime("%Y/%m/%d"),
          tx[:splits].any? {|y| y[:reconciled] } ? '* ' : '',
          tx[:description]
        ]] + tx[:splits].map {|split|
          account = accounts[split[:account]]

          value = if split[:action]
            "%i %s" % [split[:quantity].to_i, account[:commodity]]
          elsif foreign_commodity?(account[:commodity], tx[:currency])
            # GnuCash's value is in the transaction currency, quantity in the
            # account's commodity. Ledger needs the total cost to balance;
            # @@ takes an absolute amount, its sign follows the quantity's.
            "%s @@ %s" % [
              format_money(split[:quantity], account[:commodity]),
              format_money(split[:value].abs, tx[:currency])
            ]
          else
            format_money(split[:quantity], account[:commodity])
          end
          "  %-#{column_width}s%s" % [account[:name], value]
        }).join("\n")
      end.join("\n\n")
    end

    private

    def foreign_commodity?(commodity, currency)
      commodity && currency && commodity != currency
    end

    def format_money(amount, commodity)
      symbol = CURRENCY_SYMBOLS[commodity]
      if symbol
        symbol + format_amount(amount)
      elsif commodity
        "%s %s" % [format_amount(amount), commodity]
      else
        '$' + format_amount(amount)
      end
    end

    # Plain decimal notation: Float#to_s switches to scientific notation for
    # small values (1.0e-06), which ledger can't read.
    def format_amount(amount)
      BigDecimal(amount.to_s).to_s('F')
    end

    # Shelved
    def to_xml
      builder = Nokogiri::XML::Builder.new do |xml|
        xml.ledger('xmlns:tr' => '', 'xmlns:en' => '') {
          transactions.each do |tx|
            xml.entry {
              xml['en'].date(tx[:date].strftime("%Y/%m/%d"))
              xml['en'].payee(tx[:description])
              xml['en'].cleared if tx[:splits].any? {|x| x[:reconciled]}
              xml['en'].transactions {
                tx[:splits].each do |split|
                  xml.transaction {
                    xml['tr'].account accounts[split[:account]][:name]
                    xml.value(:type => 'amount') {
                      xml.commodity(:flags => 'PT') {
                        xml.symbol '$'
                      }
                      xml.quantity split[:value]
                    }
                  }
                end
              }
            }
          end
        }
      end
      builder.to_xml
    end

    def parse_value(value)
      if value
        value.text.split("/").map(&:to_f).inject {|a, b| a / b }
      else
        0
      end
    end

    def resolve_accounts(accounts)
      resolve_name = lambda do |id|
        if accounts[id][:parent]
          [resolve_name[accounts[id][:parent]], accounts[id][:name]].flatten.join(':')
        else
          []
        end
      end

      accounts.inject({}) do |a, (id, account)|
        a.update(id => account.merge(:name => resolve_name[id]))
      end
    end
  end
end
