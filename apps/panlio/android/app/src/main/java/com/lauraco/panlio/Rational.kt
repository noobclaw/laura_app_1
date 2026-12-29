package com.lauraco.panlio

import java.math.BigInteger
import java.util.Locale

class Rational private constructor(val n: BigInteger, val d: BigInteger) : Comparable<Rational> {
    constructor(n: Long, d: Long = 1) : this(n.toBigInteger(), d.toBigInteger())
    private fun reduced(num: BigInteger, den: BigInteger): Rational {
        if (den.signum() <= 0) return Rational(0,0)
        val gcd = num.gcd(den)
        return Rational(num/gcd,den/gcd)
    }
    val valid get() = d.signum() > 0
    val value get() = if (valid) n.toDouble()/d.toDouble() else 0.0
    val ceiling get() = if(valid) ((n+d-BigInteger.ONE)/d).toLong() else 0L
    operator fun plus(v: Rational) = reduced(n*v.d+v.n*d,d*v.d)
    operator fun minus(v: Rational) = reduced(n*v.d-v.n*d,d*v.d)
    operator fun times(v: Rational) = reduced(n*v.n,d*v.d)
    operator fun div(v: Rational) = reduced(n*v.d,d*v.n)
    override fun compareTo(other: Rational) = (n*other.d).compareTo(other.n*d)
    override fun equals(other: Any?) = other is Rational && valid == other.valid && compareTo(other)==0
    override fun hashCode() = value.hashCode()
    override fun toString(): String {
        if (!valid) return "?"
        if (n%d == BigInteger.ZERO) return (n/d).toString()
        return (if (n/d == BigInteger.ZERO) "" else (n/d).toString()+" ") + (n%d).toString()+"/"+d
    }
    val display get() = if(d <= 16.toBigInteger()) toString() else String.format(Locale.US,"%.1f", value).removeSuffix(".0")
    companion object {
        val zero = Rational(0)
        fun expand(s: String) = s.map { Data.catalog.fractions[it.toString()]?.let { f -> " "+f } ?: it.toString() }.joinToString("").trim()
        fun parse(s: String): Rational? {
            val parts = expand(s).split(Regex("\\s+"))
            if (parts.size > 2) return null
            var total = zero
            for (part in parts) {
                if(!part.matches(Regex("""(?:\d{1,15}(?:/\d{1,9})?|\d{0,15}\.\d{1,9})"""))) return null
                val bits = part.split('/','.')
                val a = bits[0].toLongOrNull() ?: 0L
                total += when {
                    bits.size == 1 -> Rational(a)
                    '.' in part -> Rational(a)+Rational(bits[1].toLong(),BigInteger.TEN.pow(bits[1].length).toLong())
                    else -> Rational(a,bits[1].toLong())
                }
            }
            return total.takeIf { it.valid }
        }
    }
}
