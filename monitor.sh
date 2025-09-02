#!/bin/bash

echo "监控 Solana 巨鲸数据..."
echo "按 Ctrl+C 停止监控"
echo ""

while true; do
    clear
    echo "=== Solana 巨鲸数据监控 ==="
    echo "时间: $(date)"
    echo ""
    
    # 显示总记录数
    echo "总记录数:"
    psql -d goldsky_solana -t -c "SELECT COUNT(*) FROM token_transfers;"
    echo ""
    
    # 显示最近的5条记录
    echo "最近的5条记录:"
    psql -d goldsky_solana -c "
    SELECT 
        block_timestamp,
        from_address,
        to_address,
        mint,
        value,
        tx_signature
    FROM token_transfers 
    ORDER BY created_at DESC 
    LIMIT 5;
    "
    echo ""
    
    # 显示按地址分组的统计
    echo "按地址分组的交易统计:"
    psql -d goldsky_solana -c "
    SELECT 
        from_address,
        COUNT(*) as tx_count
    FROM token_transfers 
    GROUP BY from_address 
    ORDER BY tx_count DESC 
    LIMIT 5;
    "
    
    sleep 5
done

