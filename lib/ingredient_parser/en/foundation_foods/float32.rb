# frozen_string_literal: true

module IngredientParser
  module En
    module FoundationFoods
      # The float32 arithmetic of NumPy 2 on macOS arm64, reproduced bit for bit:
      # NumPy's own loops, Accelerate's cblas_sdot and cblas_sgemv for 35-element
      # rows, and Apple libm's expf. A Float holds each float32 value exactly.
      module Float32
        MASK64 = 0xFFFF_FFFF_FFFF_FFFF

        # Accelerate cblas_sdot(35, x, 1, y, 1) on 16-byte aligned vectors, recovered
        # by probing: the summation tree of the products and, for each index, the
        # indices whose partial sum it is fused (fmadd) onto with an unrounded product.
        SDOT_TREE = [
          [[[26, [[18, 33], 10]], [[22, [[14, 2], 6]], 30]], [[24, [8, 16]], [28, [[[12, 0], 4], 20]]]],
          [[[27, [11, [34, 19]]], [[23, [[15, 3], 7]], 31]], [[[21, [5, [1, 13]]], 29], [[9, [32, 17]], 25]]]
        ].freeze
        SDOT_FUSED_ONTO = {
          12 => [0], 13 => [1], 14 => [2], 15 => [3], 17 => [32], 18 => [33], 19 => [34],
          20 => [0, 4, 12], 21 => [1, 5, 13], 22 => [2, 6, 14], 23 => [3, 7, 15], 24 => [8, 16],
          25 => [9, 17, 32], 26 => [10, 18, 33], 27 => [11, 19, 34], 28 => [0, 4, 12, 20],
          29 => [1, 5, 13, 21], 30 => [2, 6, 14, 22], 31 => [3, 7, 15, 23]
        }.freeze

        # Apple libm expf (arm64): 2^(N/128) table lookup and a degree 2 polynomial in
        # double precision. Constants and table read from libsystem_m.dylib; table entry
        # j is the bits of 2^(j/128) minus j << 45.
        EXPF_INV_LN2_128 = [0x40671547652b82fe].pack("Q>").unpack1("G")
        EXPF_SHIFT = [0x4338000000000000].pack("Q>").unpack1("G")
        EXPF_SHIFT_BITS = 0x4338000000000000
        EXPF_C2 = [0x3eeebfbdff30d656].pack("Q>").unpack1("G")
        EXPF_C1 = [0x3f762e4453e10dae].pack("Q>").unpack1("G")
        EXPF_FLT_MAX = [0x7f7fffff].pack("L>").unpack1("g")
        EXPF_TABLE = %w[
          3ff0000000000000 3feff63da9fb3335 3fefec9a3e778061 3fefe315e86e7f85
          3fefd9b0d3158574 3fefd06b29ddf6de 3fefc74518759bc8 3fefbe3ecac6f383
          3fefb5586cf9890f 3fefac922b7247f7 3fefa3ec32d3d1a2 3fef9b66affed31b
          3fef9301d0125b51 3fef8abdc06c31cc 3fef829aaea92de0 3fef7a98c8a58e51
          3fef72b83c7d517b 3fef6af9388c8dea 3fef635beb6fcb75 3fef5be084045cd4
          3fef54873168b9aa 3fef4d5022fcd91d 3fef463b88628cd6 3fef3f49917ddc96
          3fef387a6e756238 3fef31ce4fb2a63f 3fef2b4565e27cdd 3fef24dfe1f56381
          3fef1e9df51fdee1 3fef187fd0dad990 3fef1285a6e4030b 3fef0cafa93e2f56
          3fef06fe0a31b715 3fef0170fc4cd831 3feefc08b26416ff 3feef6c55f929ff1
          3feef1a7373aa9cb 3feeecae6d05d866 3feee7db34e59ff7 3feee32dc313a8e5
          3feedea64c123422 3feeda4504ac801c 3feed60a21f72e2a 3feed1f5d950a897
          3feece086061892d 3feeca41ed1d0057 3feec6a2b5c13cd0 3feec32af0d7d3de
          3feebfdad5362a27 3feebcb299fddd0d 3feeb9b2769d2ca7 3feeb6daa2cf6642
          3feeb42b569d4f82 3feeb1a4ca5d920f 3feeaf4736b527da 3feead12d497c7fd
          3feeab07dd485429 3feea9268a5946b7 3feea76f15ad2148 3feea5e1b976dc09
          3feea47eb03a5585 3feea34634ccc320 3feea23882552225 3feea155d44ca973
          3feea09e667f3bcd 3feea012750bdabf 3fee9fb23c651a2f 3fee9f7df9519484
          3fee9f75e8ec5f74 3fee9f9a48a58174 3fee9feb564267c9 3feea0694fde5d3f
          3feea11473eb0187 3feea1ed0130c132 3feea2f336cf4e62 3feea427543e1a12
          3feea589994cce13 3feea71a4623c7ad 3feea8d99b4492ed 3feeaac7d98a6699
          3feeace5422aa0db 3feeaf3216b5448c 3feeb1ae99157736 3feeb45b0b91ffc6
          3feeb737b0cdc5e5 3feeba44cbc8520f 3feebd829fde4e50 3feec0f170ca07ba
          3feec49182a3f090 3feec86319e32323 3feecc667b5de565 3feed09bec4a2d33
          3feed503b23e255d 3feed99e1330b358 3feede6b5579fdbf 3feee36bbfd3f37a
          3feee89f995ad3ad 3feeee07298db666 3feef3a2b84f15fb 3feef9728de5593a
          3feeff76f2fb5e47 3fef05b030a1064a 3fef0c1e904bc1d2 3fef12c25bd71e09
          3fef199bdd85529c 3fef20ab5fffd07a 3fef27f12e57d14b 3fef2f6d9406e7b5
          3fef3720dcef9069 3fef3f0b555dc3fa 3fef472d4a07897c 3fef4f87080d89f2
          3fef5818dcfba487 3fef60e316c98398 3fef69e603db3285 3fef7321f301b460
          3fef7c97337b9b5f 3fef864614f5a129 3fef902ee78b3ff6 3fef9a51fbc74c83
          3fefa4afa2a490da 3fefaf482d8e67f1 3fefba1bee615a27 3fefc52b376bba97
          3fefd0765b6e4540 3fefdbfdad9cbe14 3fefe7c1819e90d8 3feff3c22b8f71f1
        ].map { |hex| Integer(hex, 16) }.freeze

        module_function

        def round(value) = [value].pack("f").unpack1("f")

        def round_all(values) = values.pack("f*").unpack("f*")

        # np.add.reduce over contiguous float32 values: NumPy's pairwise summation.
        def pairwise_sum(values)
          n = values.size
          if n < 8
            values.reduce(-0.0) { |sum, value| round(sum + value) }
          elsif n <= 128
            r = values[0, 8]
            unrolled = n - (n % 8)
            i = 8
            while i < unrolled
              r = round_all([r[0] + values[i], r[1] + values[i + 1], r[2] + values[i + 2], r[3] + values[i + 3],
                r[4] + values[i + 4], r[5] + values[i + 5], r[6] + values[i + 6], r[7] + values[i + 7]])
              i += 8
            end
            r = round_all([r[0] + r[1], r[2] + r[3], r[4] + r[5], r[6] + r[7]])
            r = round_all([r[0] + r[1], r[2] + r[3]])
            sum = round(r[0] + r[1])
            while i < n
              sum = round(sum + values[i])
              i += 1
            end
            sum
          else
            half = n / 2
            half -= half % 8
            round(pairwise_sum(values[0, half]) + pairwise_sum(values[half..]))
          end
        end

        # np.add.reduce(rows, axis=0) for float32 rows: one running sum per column.
        def column_sums(rows)
          rows.drop(1).reduce(rows.first) do |sums, row|
            round_all(sums.each_with_index.map { |sum, j| sum + row[j] })
          end
        end

        def sdot(x, y)
          products = x.each_with_index.map { |value, j| value * y[j] }
          sdot_node(SDOT_TREE, products)
        end

        # One element of Accelerate cblas_sgemv for a row-major matrix with 35 columns
        # (as used for the 10856 x 35 uSIF index): rounded products, 16 lanes over
        # j, j + 32, j + 16, then a fixed reduction of the lanes.
        def sgemv_row(row, x)
          p = round_all(Array.new(35) { |j| row[j] * x[j] })
          head = round_all([p[0] + p[32], p[1] + p[33], p[2] + p[34]])
          l = round_all(Array.new(16) { |k| ((k < 3) ? head[k] : p[k]) + p[k + 16] })
          pairs = round_all([l[0] + l[8], l[4] + l[12], l[1] + l[9], l[5] + l[13],
            l[2] + l[10], l[6] + l[14], l[3] + l[11], l[7] + l[15]])
          c = round_all([pairs[0] + pairs[1], pairs[2] + pairs[3], pairs[4] + pairs[5], pairs[6] + pairs[7]])
          round(round(round(c[0] + c[1]) + c[2]) + c[3])
        end

        def expf(x)
          bits = [x].pack("g").unpack1("N")
          if ((bits >> 23) & 0xff) >= 0x86
            return 0.0 if x < 0

            return round(x * EXPF_FLT_MAX)
          end

          shifted = fma(EXPF_INV_LN2_128, x, EXPF_SHIFT)
          n = shifted - EXPF_SHIFT
          r = fma(EXPF_INV_LN2_128, x, -n)
          index_bits = (EXPF_SHIFT_BITS + n.to_i) & MASK64
          scale_bits = (EXPF_TABLE[index_bits & 0x7f] + (index_bits << 45)) & MASK64
          scale = [scale_bits].pack("Q>").unpack1("G")
          q = fma(EXPF_C2, r, EXPF_C1) * r
          round(fma(q, scale, scale))
        end

        # Correctly rounded a * b + c for finite doubles, like an fmadd instruction.
        def fma(a, b, c)
          return (a * b) + c if a.zero? || b.zero? || !(a.finite? && b.finite? && c.finite?)
          return a * b if c.zero?

          ma, ea = decompose(a)
          mb, eb = decompose(b)
          mc, ec = decompose(c)
          mp = ma * mb
          ep = ea + eb
          if ep <= ec
            scaled_to_float(mp + (mc << (ec - ep)), ep)
          else
            scaled_to_float((mp << (ep - ec)) + mc, ec)
          end
        end

        def sdot_node(node, products)
          return round(products[node]) if node.is_a?(Integer)

          left, right = node
          [[left, right], [right, left]].each do |leaf, other|
            next unless leaf.is_a?(Integer) && (leaves(other) - SDOT_FUSED_ONTO.fetch(leaf, [])).empty?

            return round_exact_sum(sdot_node(other, products), products[leaf])
          end
          round(sdot_node(left, products) + sdot_node(right, products))
        end

        def leaves(node) = node.is_a?(Integer) ? [node] : leaves(node[0]) + leaves(node[1])

        # Float32 rounding of the exact a + b. Rounding the double sum first is only
        # wrong when that sum lands exactly halfway between two float32 values.
        def round_exact_sum(a, b)
          sum = a + b
          rounded = round(sum)
          return rounded if rounded == sum
          return rounded unless ([sum].pack("G").unpack1("Q>") & 0x1FFFFFFF) == 0x10000000

          b_virtual = sum - a
          error = (a - (sum - b_virtual)) + (b - b_virtual)
          return rounded if error.zero?

          neighbour = next_float32(rounded, (sum > rounded) ? 1 : -1)
          if error.positive?
            [rounded, neighbour].max
          else
            [rounded, neighbour].min
          end
        end

        def next_float32(value, direction)
          bits = [value].pack("g").unpack1("l>")
          step = (value.negative? ? -direction : direction)
          [bits + step].pack("l>").unpack1("g")
        end

        def decompose(value)
          mantissa, exponent = Math.frexp(value)
          [(mantissa * 9007199254740992.0).to_i, exponent - 53]
        end

        def scaled_to_float(n, exponent)
          return 0.0 if n.zero?

          magnitude = n.abs
          extra = magnitude.bit_length - 53
          if extra.positive?
            quotient = magnitude >> extra
            remainder = magnitude & ((1 << extra) - 1)
            half = 1 << (extra - 1)
            quotient += 1 if remainder > half || (remainder == half && quotient.odd?)
            magnitude = quotient
            exponent += extra
          end
          Math.ldexp(n.negative? ? -magnitude : magnitude, exponent)
        end
        private_class_method :sdot_node, :leaves, :round_exact_sum, :next_float32, :decompose, :scaled_to_float
      end
    end
  end
end
