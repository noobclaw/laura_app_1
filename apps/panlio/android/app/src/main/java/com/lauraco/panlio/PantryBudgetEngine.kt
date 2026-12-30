package com.lauraco.panlio

import kotlinx.serialization.Serializable
@Serializable data class Lot(val qty:String="",val size:String="",val price:String="",val store:String="",val zone:String="",val confirmed:Boolean=false,val confirmedDate:Long=0)
sealed interface Budget {
    data object WithinBudget: Budget
    data object OverBudget: Budget
    data class BudgetIncomplete(val unpricedCount:Int): Budget
}
data class Pack(val net:Rational?,val packs:Long,val cost:Long?,val surplus:Rational) {
    val priced get() = cost != null
}
object PantryBudgetEngine {
    fun quantity(text:String,dimension:String,metric:Boolean):Rational? {
        val value=text.replace(',','.')
        Rational.parse(value)?.let { return it }
        val parsed=IngredientParser.parse(value+" lotmarker",metric)
        return parsed.amount?.takeIf { parsed.name=="lotmarker" && parsed.dimension==dimension && it.valid }
    }
    fun normalized(lot:Lot,dimension:String,metric:Boolean)=lot.copy(
        qty=quantity(lot.qty,dimension,metric)?.toString().orEmpty(),
        size=quantity(lot.size,dimension,metric)?.toString() ?: if (lot.size.isBlank()) "" else "?")
    fun purchase(need:Rational?,lot:Lot,deduct:Boolean,optimize:Boolean=true):Pack {
        val stock=if(deduct && lot.confirmed) Rational.parse(lot.qty) ?: Rational.zero else Rational.zero
        val usePack = optimize && lot.size.isNotBlank()
        if (need==null) {
            val cost = if (usePack) null else subtotal(lot.price,1)
            return Pack(null,if (cost == null) 0L else 1L,cost,Rational.zero)
        }
        val net=maxOf(need-stock,Rational.zero)
        if(net==Rational.zero) return Pack(net,0,0,Rational.zero)
        val size=Rational.parse(lot.size) ?: Rational.zero
        val ratio=net/size
        val packs = if (usePack) ratio.ceiling else 1L
        val extra = if (usePack && ratio.valid) size*Rational(packs)-net else Rational.zero
        return Pack(net,packs,subtotal(lot.price,packs),extra)
    }
    private fun subtotal(raw:String,packs:Long):Long? {
        val price=Rational.parse(raw.replace(',','.')) ?: return null
        val cents=price*Rational(100)*Rational(packs)
        return cents.takeIf {
            packs>0 && it.d==java.math.BigInteger.ONE && it.n.signum()>=0 && it.n<10000000000L.toBigInteger()
        }?.n?.toLong()
    }
    fun budget(costs:List<Long?>,cap:Long):Budget {
        val missing=costs.count { it==null }
        return when {
            missing>0 -> Budget.BudgetIncomplete(missing)
            costs.filterNotNull().sum()>cap -> Budget.OverBudget
            else -> Budget.WithinBudget
        }
    }
}
